import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import '../models/stock.dart';
import 'mongo_service.dart';
import 'permission_service.dart';

/// Erreur renvoyée par l'API du stock, avec le message lisible du serveur.
class StockException implements Exception {
  final String message;
  StockException(this.message);
  @override
  String toString() => message;
}

/// Appels du module « Stock matériel » (routes /stock/* et /files du backend). Envoie le
/// compte connecté en X-Actor : chaque modification garde qui l'a faite.
class StockService {
  StockService._();
  static final StockService instance = StockService._();

  String get _root => MongoService().baseUrl;
  String get _base => '$_root/stock';

  String get _actor => MongoService().currentUser?.name ?? MongoService().currentUsineUser?.name ?? 'app';

  /// Bâtiments du compte rattaché (« a,b »), null s'il les voit tous : envoyé aux listes
  /// (livraisons, transferts, matériel sur site, pastilles) pour qu'il ne voie que les siens.
  String? get _onlyFarms => PermissionService.instance.attachedFarmIds?.join(',');

  /// Livraisons et transferts : tous les bâtiments pour le travail du magasin central.
  String? get _flowFarms => PermissionService.instance.stockCentral ? null : _onlyFarms;

  Map<String, String> get _headers => {'Content-Type': 'application/json', 'X-Actor': _actor};

  dynamic _decode(http.Response r) {
    final body = r.body.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));
    if (r.statusCode >= 200 && r.statusCode < 300) return body;
    var msg = 'Erreur ${r.statusCode}';
    if (body is Map && body['detail'] != null) {
      final d = body['detail'];
      if (d is String) {
        msg = d;
      } else if (d is List && d.isNotEmpty && d.first is Map) {
        msg = (d.first['msg'] ?? msg).toString().replaceFirst('Value error, ', '');
      }
    }
    throw StockException(msg);
  }

  Uri _uri(String path, [Map<String, String>? query]) {
    final u = Uri.parse('$_base$path');
    return query == null || query.isEmpty ? u : u.replace(queryParameters: query);
  }

  Future<dynamic> _get(String path, [Map<String, String>? q]) async =>
      _decode(await http.get(_uri(path, q), headers: _headers));
  Future<dynamic> _post(String path, Object body) async =>
      _decode(await http.post(_uri(path), headers: _headers, body: jsonEncode(body)));
  Future<dynamic> _put(String path, Object body) async =>
      _decode(await http.put(_uri(path), headers: _headers, body: jsonEncode(body)));
  Future<dynamic> _patch(String path, Map<String, String> q) async =>
      _decode(await http.patch(_uri(path, q), headers: _headers));
  Future<dynamic> _delete(String path) async => _decode(await http.delete(_uri(path), headers: _headers));

  List<Map<String, dynamic>> _list(dynamic v) => (v as List).map((e) => Map<String, dynamic>.from(e)).toList();

  /// Accueil du module : catégories et chiffres clés.
  Future<StockMeta> meta() async => StockMeta.fromMap(Map<String, dynamic>.from(await _get('/meta')));

  // --- Catégories ----------------------------------------------------------------------
  Future<List<StockCategory>> categories({bool includeInactive = false}) async => _list(
    await _get('/categories', {if (includeInactive) 'includeInactive': 'true'}),
  ).map(StockCategory.fromMap).toList();

  Future<void> saveCategory({
    String? id,
    required String name,
    required String icon,
    required bool requiresFridge,
    required bool perishableDefault,
  }) async {
    final body = {'name': name, 'icon': icon, 'requiresFridge': requiresFridge, 'perishableDefault': perishableDefault};
    id == null ? await _post('/categories', body) : await _put('/categories/$id', body);
  }

  Future<void> setCategoryActive(String id, bool active) => _patch('/categories/$id/active', {'active': '$active'});

  // --- Unités de suivi ----------------------------------------------------------------
  Future<List<StockUnit>> units({bool includeInactive = false}) async =>
      _list(await _get('/units', {if (includeInactive) 'includeInactive': 'true'})).map(StockUnit.fromMap).toList();

  Future<void> saveUnit({String? id, required String name}) async =>
      id == null ? await _post('/units', {'name': name}) : await _put('/units/$id', {'name': name});

  /// Crée une unité et la renvoie (pour la choisir aussitôt dans la fiche article).
  Future<StockUnit> createUnit(String name) async =>
      StockUnit.fromMap(Map<String, dynamic>.from(await _post('/units', {'name': name})));

  Future<void> setUnitActive(String id, bool active) => _patch('/units/$id/active', {'active': '$active'});

  // --- Chauffeurs ---------------------------------------------------------------------
  Future<List<StockDriver>> drivers({bool includeInactive = false}) async =>
      _list(await _get('/drivers', {if (includeInactive) 'includeInactive': 'true'})).map(StockDriver.fromMap).toList();

  /// Crée (id null) ou modifie un chauffeur ; renvoie la fiche (pour le choisir aussitôt).
  Future<StockDriver> saveDriver({String? id, required String name, String? phone, String? note}) async {
    final body = {'name': name, 'phone': phone, 'note': note};
    return StockDriver.fromMap(
      Map<String, dynamic>.from(id == null ? await _post('/drivers', body) : await _put('/drivers/$id', body)),
    );
  }

  Future<void> setDriverActive(String id, bool active) => _patch('/drivers/$id/active', {'active': '$active'});

  // --- Livraisons aux bâtiments (M4) -------------------------------------------------------
  /// Historique : (total, compteurs {in_transit, received, gaps}, page).
  Future<(int, Map<String, int>, List<StockDelivery>)> deliveries({
    String? status,
    String? farmId,
    String? requestId,
    bool gaps = false,
    int skip = 0,
    int limit = 30,
  }) async {
    final res = Map<String, dynamic>.from(
      await _get('/deliveries', {
        if (status != null) 'status': status,
        if (requestId != null) 'requestId': requestId,
        if (farmId != null) 'farmId': farmId,
        if (farmId == null && requestId == null && _flowFarms != null) 'farmIds': _flowFarms!,
        if (gaps) 'gaps': 'true',
        'skip': '$skip',
        'limit': '$limit',
      }),
    );
    return (
      (res['total'] as num).toInt(),
      Map<String, dynamic>.from(res['counts']).map((k, v) => MapEntry(k, (v as num).toInt())),
      _list(res['items']).map(StockDelivery.fromMap).toList(),
    );
  }

  Future<StockDelivery> delivery(String id) async =>
      StockDelivery.fromMap(Map<String, dynamic>.from(await _get('/deliveries/$id')));

  /// Validation de l'expédition : lot et chauffeur ; la quantité prévalidée (jamais modifiée)
  /// sort du stock à ce moment et la livraison part en route.
  Future<StockDelivery> shipDelivery(String id, {required String lotId, String? driverId}) async =>
      StockDelivery.fromMap(
        Map<String, dynamic>.from(await _post('/deliveries/$id/ship', {'lotId': lotId, 'driverId': driverId})),
      );

  /// Expédie toute une demande en une fois : un lot par livraison, un seul chauffeur (aucun :
  /// remis en main propre). Tout part ou rien ne part.
  Future<List<StockDelivery>> shipDeliveries(
    List<({String deliveryId, String lotId})> lines, {
    String? driverId,
  }) async {
    final res = Map<String, dynamic>.from(
      await _post('/deliveries/ship-batch', {
        'lines': [
          for (final l in lines) {'deliveryId': l.deliveryId, 'lotId': l.lotId},
        ],
        'driverId': driverId,
      }),
    );
    return [for (final d in res['items'] as List) StockDelivery.fromMap(Map<String, dynamic>.from(d))];
  }

  /// Annule une livraison encore à expédier (motif obligatoire).
  Future<StockDelivery> cancelDelivery(String id, {required String reason}) async =>
      StockDelivery.fromMap(Map<String, dynamic>.from(await _post('/deliveries/$id/cancel', {'reason': reason})));

  /// Le bâtiment confirme l'arrivée (quantité reçue, état, remarque).
  Future<StockDelivery> receiveDelivery(
    String id, {
    required double quantity,
    String state = 'bon',
    String? note,
  }) async => StockDelivery.fromMap(
    Map<String, dynamic>.from(
      await _post('/deliveries/$id/receive', {'quantity': quantity, 'state': state, 'note': note}),
    ),
  );

  /// Créer une expédition vers un bâtiment sans liste des besoins (stock.envoi_direct) : elle
  /// attend « À expédier ». Renvoie son numéro (EV-…).
  Future<String> createShipment({
    required String farmId,
    required List<({String itemId, double quantity})> lines,
    String? note,
  }) async {
    final res = Map<String, dynamic>.from(
      await _post('/deliveries/direct', {
        'farmId': farmId,
        'lines': [
          for (final l in lines) {'itemId': l.itemId, 'quantity': l.quantity},
        ],
        'note': note,
      }),
    );
    return res['number'] as String? ?? '';
  }

  // --- Inventaire des bâtiments ---------------------------------------------------------
  /// Inventaires, plus récent d'abord. Compte rattaché (sans validation) : ses bâtiments seulement.
  Future<(int, Map<String, int>, List<StockInventory>)> inventories({
    String? status,
    int skip = 0,
    int limit = 30,
  }) async {
    final res = Map<String, dynamic>.from(
      await _get('/inventories', {
        if (status != null) 'status': status,
        if (_flowFarms != null) 'farmIds': _flowFarms!,
        'skip': '$skip',
        'limit': '$limit',
      }),
    );
    return (
      (res['total'] as num).toInt(),
      Map<String, dynamic>.from(res['counts']).map((k, v) => MapEntry(k, (v as num).toInt())),
      _list(res['items']).map(StockInventory.fromMap).toList(),
    );
  }

  Future<StockInventory> inventory(String id) async =>
      StockInventory.fromMap(Map<String, dynamic>.from(await _get('/inventories/$id')));

  /// Demander un inventaire : ce qui a été compté (en stock), article par article.
  Future<StockInventory> createInventory({
    required String farmId,
    required List<({String itemId, double counted})> lines,
    String? note,
    bool direct = false, // inventaire de départ : appliqué tout de suite
  }) async => StockInventory.fromMap(
    Map<String, dynamic>.from(
      await _post('/inventories', {
        'farmId': farmId,
        'lines': [
          for (final l in lines) {'itemId': l.itemId, 'countedQuantity': l.counted},
        ],
        'note': note,
        'direct': direct,
      }),
    ),
  );

  Future<StockInventory> validateInventory(String id) async =>
      StockInventory.fromMap(Map<String, dynamic>.from(await _post('/inventories/$id/validate', {})));

  Future<StockInventory> rejectInventory(String id, String reason) async =>
      StockInventory.fromMap(Map<String, dynamic>.from(await _post('/inventories/$id/reject', {'reason': reason})));

  /// Réceptionner plusieurs livraisons en une fois (toute une liste des besoins) : tout ou rien.
  Future<void> receiveDeliveries(
    List<({String deliveryId, double quantity, String state, String? note})> lines,
  ) async => _post('/deliveries/receive-batch', {
    'lines': [
      for (final l in lines) {'deliveryId': l.deliveryId, 'quantity': l.quantity, 'state': l.state, 'note': l.note},
    ],
  });

  /// Retour en stock (correction d'une erreur) dans le lot et le lieu d'origine.
  Future<StockDelivery> returnDelivery(String id, {required double quantity, required String reason}) async =>
      StockDelivery.fromMap(
        Map<String, dynamic>.from(await _post('/deliveries/$id/return', {'quantity': quantity, 'reason': reason})),
      );

  // --- Matériel sur site et transferts (M5) -----------------------------------------------
  /// allFarms : tous les bâtiments, sans le filtre du rattachement (historique « Déjà utilisé »
  /// avec stock.utilisations).
  Future<List<StockSite>> sites({bool allFarms = false}) async => _list(
    await _get('/sites', {if (!allFarms && _onlyFarms != null) 'farmIds': _onlyFarms!}),
  ).map(StockSite.fromMap).toList();

  /// Tout le matériel des bâtiments (bâtiment × article × lot) — seulement ceux du compte s'il est rattaché.
  Future<List<StockSiteItem>> allSiteItems() async => _list(
    await _get('/sites/items', {if (_onlyFarms != null) 'farmIds': _onlyFarms!}),
  ).map(StockSiteItem.fromMap).toList();

  /// Déclarer l'utilisation de matériel dans un bâtiment : une quantité, ou tout le lot.
  Future<void> useOnSite(
    String farmId, {
    required String itemId,
    required String lotNumber,
    double? quantity,
    bool all = false,
    String? note,
  }) async => _post('/sites/$farmId/use', {
    'itemId': itemId,
    'lotNumber': lotNumber,
    'quantity': quantity,
    'all': all,
    'note': note,
  });

  /// Historique de ce qui a été utilisé dans les bâtiments (un bâtiment, ou ceux du compte).
  /// Historique des sorties (cassé, périmé…) : sans stock.sorties, seulement ses bâtiments.
  Future<StockExits> siteExits({
    String? farmId,
    String? reason,
    DateTime? dateFrom,
    DateTime? dateTo,
    String? search,
    bool oldestFirst = false,
    int skip = 0,
    int limit = 50,
  }) async {
    String day(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final farms = farmId ?? (PermissionService.instance.canSeeExits ? null : _onlyFarms);
    final res = Map<String, dynamic>.from(
      await _get('/sites/exits', {
        if (farms != null) 'farmIds': farms,
        if (reason != null) 'reason': reason,
        if (dateFrom != null) 'dateFrom': day(dateFrom),
        if (dateTo != null) 'dateTo': day(dateTo),
        if (search != null && search.isNotEmpty) 'search': search,
        'order': oldestFirst ? 'asc' : 'desc',
        'skip': '$skip',
        'limit': '$limit',
      }),
    );
    return StockExits(
      total: (res['total'] as num?)?.toInt() ?? 0,
      entries: _list(res['items']).map(StockSiteEntry.fromMap).toList(),
      totals: _list(res['totals']).map(StockUsageTotal.fromMap).toList(),
      reasons: {for (final r in _list(res['reasons'])) r['reason'] as String: (r['count'] as num).toInt()},
    );
  }

  Future<StockUsage> siteUsage({
    String? farmId,
    DateTime? dateFrom,
    DateTime? dateTo,
    String? search,
    bool oldestFirst = false,
    int skip = 0,
    int limit = 50,
  }) async {
    String day(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    final farms = farmId ?? (PermissionService.instance.canSeeUsage ? null : _onlyFarms);
    final res = Map<String, dynamic>.from(
      await _get('/sites/usage', {
        if (farms != null) 'farmIds': farms,
        if (dateFrom != null) 'dateFrom': day(dateFrom),
        if (dateTo != null) 'dateTo': day(dateTo),
        if (search != null && search.isNotEmpty) 'search': search,
        'order': oldestFirst ? 'asc' : 'desc',
        'skip': '$skip',
        'limit': '$limit',
      }),
    );
    return StockUsage(
      total: (res['total'] as num?)?.toInt() ?? 0,
      entries: _list(res['items']).map(StockSiteEntry.fromMap).toList(),
      totals: _list(res['totals']).map(StockUsageTotal.fromMap).toList(),
    );
  }

  /// Mettre en utilisation : des unités EN STOCK passent EN UTILISATION (ex. on ouvre un savon).
  Future<void> openOnSite(
    String farmId, {
    required String itemId,
    required String lotNumber,
    required double quantity,
    String? note,
  }) async =>
      _post('/sites/$farmId/open', {'itemId': itemId, 'lotNumber': lotNumber, 'quantity': quantity, 'note': note});

  /// Terminé : des unités EN UTILISATION sont finies et sortent du bâtiment.
  /// Sortir du matériel du stock d'un bâtiment, avec la raison (casse, perime, perdu, donne, autre).
  /// source : 'stock' (en stock) ou 'inUse' (en utilisation).
  Future<void> exitFromSite(
    String farmId, {
    required String itemId,
    required String lotNumber,
    required double quantity,
    required String reason,
    String source = 'stock',
    String? note,
  }) => _post('/sites/$farmId/exit', {
    'itemId': itemId,
    'lotNumber': lotNumber,
    'quantity': quantity,
    'reason': reason,
    'source': source,
    'note': note,
  });

  Future<void> finishOnSite(
    String farmId, {
    required String itemId,
    required String lotNumber,
    required double quantity,
    String? note,
  }) async =>
      _post('/sites/$farmId/finish', {'itemId': itemId, 'lotNumber': lotNumber, 'quantity': quantity, 'note': note});

  Future<List<StockSiteItem>> siteItems(String farmId) async =>
      _list(Map<String, dynamic>.from(await _get('/sites/$farmId'))['items']).map(StockSiteItem.fromMap).toList();

  Future<(int, List<StockSiteEntry>)> siteJournal(String farmId, {int skip = 0, int limit = 30}) async {
    final res = Map<String, dynamic>.from(await _get('/sites/$farmId/journal', {'skip': '$skip', 'limit': '$limit'}));
    return ((res['total'] as num).toInt(), _list(res['items']).map(StockSiteEntry.fromMap).toList());
  }

  /// Où se trouve ce matériel dans les bâtiments.
  Future<List<StockSiteItem>> itemSites(String itemId) async =>
      _list(await _get('/items/$itemId/sites')).map(StockSiteItem.fromMap).toList();

  /// Inventaire de départ : la quantité saisie remplace celle du bâtiment.
  Future<void> setSiteInventory(
    String farmId, {
    required String itemId,
    String? lotNumber,
    required double quantity,
    String? note,
  }) =>
      _post('/sites/$farmId/inventory', {'itemId': itemId, 'lotNumber': lotNumber, 'quantity': quantity, 'note': note});

  Future<(int, Map<String, int>, List<StockTransfer>)> transfers({
    String? status,
    String? farmId,
    int skip = 0,
    int limit = 30,
  }) async {
    final res = Map<String, dynamic>.from(
      await _get('/transfers', {
        if (status != null) 'status': status,
        if (farmId != null) 'farmId': farmId,
        if (farmId == null && _flowFarms != null) 'farmIds': _flowFarms!,
        'skip': '$skip',
        'limit': '$limit',
      }),
    );
    return (
      (res['total'] as num).toInt(),
      Map<String, dynamic>.from(res['counts']).map((k, v) => MapEntry(k, (v as num).toInt())),
      _list(res['items']).map(StockTransfer.fromMap).toList(),
    );
  }

  /// Les ENVOIS des bâtiments (une carte = les produits créés ensemble), paginés par envoi.
  Future<(int, Map<String, int>, List<List<StockTransfer>>)> transferGroups({
    String? status,
    int skip = 0,
    int limit = 30,
  }) async {
    final res = Map<String, dynamic>.from(
      await _get('/transfers/groups', {
        if (status != null) 'status': status,
        if (_flowFarms != null) 'farmIds': _flowFarms!,
        'skip': '$skip',
        'limit': '$limit',
      }),
    );
    return (
      (res['total'] as num).toInt(),
      Map<String, dynamic>.from(res['counts']).map((k, v) => MapEntry(k, (v as num).toInt())),
      [
        for (final g in _list(res['items'])) [for (final l in _list(g['lines'])) StockTransfer.fromMap(l)],
      ],
    );
  }

  /// Réceptionner tout un envoi : une quantité reçue par produit, état et remarque communs.
  Future<List<StockTransfer>> receiveTransferGroup(
    String id, {
    required Map<String, double> quantities,
    String state = 'bon',
    String? note,
  }) async => [
    for (final m
        in await _post('/transfers/$id/receive-group', {
              'lines': [
                for (final e in quantities.entries) {'id': e.key, 'quantity': e.value},
              ],
              'state': state,
              'note': note,
            })
            as List)
      StockTransfer.fromMap(Map<String, dynamic>.from(m)),
  ];

  Future<StockTransfer> transfer(String id) async =>
      StockTransfer.fromMap(Map<String, dynamic>.from(await _get('/transfers/$id')));

  /// Matériel qui quitte un bâtiment : vers un autre bâtiment (toFarmId) ou retour au magasin (toLocationId).
  /// Plusieurs matériels d'un coup, même départ et même destination : un transfert par ligne.
  Future<List<StockTransfer>> createTransfers({
    required String fromFarmId,
    required List<({String itemId, String? lotNumber, double quantity})> lines,
    String? toFarmId,
    String? toLocationId,
    String? driverId,
    String? reason,
  }) async => [
    for (final m
        in await _post('/transfers/batch', {
              'fromFarmId': fromFarmId,
              'lines': [
                for (final l in lines)
                  {
                    'itemId': l.itemId,
                    'lotNumber': l.lotNumber,
                    'quantity': l.quantity,
                    // Sans lot précisé : le serveur prend les lots qui périment le plus tôt.
                    if (l.lotNumber == null) 'autoLot': true,
                  },
              ],
              'toFarmId': toFarmId,
              'toLocationId': toLocationId,
              'driverId': driverId,
              'reason': reason,
            })
            as List)
      StockTransfer.fromMap(Map<String, dynamic>.from(m)),
  ];

  Future<StockTransfer> createTransfer({
    required String fromFarmId,
    required String itemId,
    String? lotNumber,
    required double quantity,
    String? toFarmId,
    String? toLocationId,
    String? driverId,
    String? reason,
  }) async => StockTransfer.fromMap(
    Map<String, dynamic>.from(
      await _post('/transfers', {
        'fromFarmId': fromFarmId,
        'itemId': itemId,
        'lotNumber': lotNumber,
        'quantity': quantity,
        'toFarmId': toFarmId,
        'toLocationId': toLocationId,
        'driverId': driverId,
        'reason': reason,
      }),
    ),
  );

  /// Ce qui part avec ce transfert s'il est « À expédier » (lui compris).
  Future<List<StockTransfer>> transferGroup(String id) async => [
    for (final m in await _get('/transfers/$id/group') as List) StockTransfer.fromMap(Map<String, dynamic>.from(m)),
  ];

  /// Valider l'expédition d'un transfert entre bâtiments (stock.expedier) : tout le groupe part.
  Future<List<StockTransfer>> shipTransfer(String id) async => [
    for (final m in await _post('/transfers/$id/ship', {}) as List) StockTransfer.fromMap(Map<String, dynamic>.from(m)),
  ];

  /// Refuser l'expédition (tout le groupe) : rien ne bouge ; motif obligatoire.
  Future<List<StockTransfer>> rejectTransfer(String id, String note) async => [
    for (final m in await _post('/transfers/$id/reject', {'note': note}) as List)
      StockTransfer.fromMap(Map<String, dynamic>.from(m)),
  ];

  Future<StockTransfer> receiveTransfer(
    String id, {
    required double quantity,
    String state = 'bon',
    String? note,
  }) async => StockTransfer.fromMap(
    Map<String, dynamic>.from(
      await _post('/transfers/$id/receive', {'quantity': quantity, 'state': state, 'note': note}),
    ),
  );

  // --- Liste des besoins (M7) ----------------------------------------------------------
  Future<(int, Map<String, int>, List<StockNeed>)> needs({String? status, int skip = 0, int limit = 30}) async {
    final res = Map<String, dynamic>.from(
      await _get('/needs', {if (status != null) 'status': status, 'skip': '$skip', 'limit': '$limit'}),
    );
    return (
      (res['total'] as num).toInt(),
      Map<String, dynamic>.from(res['counts']).map((k, v) => MapEntry(k, (v as num).toInt())),
      _list(res['items']).map(StockNeed.fromMap).toList(),
    );
  }

  Future<StockNeed> need(String id) async => StockNeed.fromMap(Map<String, dynamic>.from(await _get('/needs/$id')));

  Future<Map<String, StockAvailability>> needsAvailability() async {
    final m = Map<String, dynamic>.from(await _get('/needs/availability'));
    return {for (final e in m.entries) e.key: StockAvailability.fromMap(Map<String, dynamic>.from(e.value as Map))};
  }

  /// Articles sensibles sous leur seuil, à proposer automatiquement.
  Future<List<StockNeedLine>> needSuggestions() async =>
      _list(await _get('/needs/suggestions')).map(StockNeedLine.fromMap).toList();

  /// Crée (id null) ou modifie un brouillon.
  Future<StockNeed> saveNeed({String? id, required List<StockNeedLine> lines, String? note}) async {
    final body = {
      'lines': [for (final l in lines) l.toBody()],
      'note': note,
    };
    return StockNeed.fromMap(
      Map<String, dynamic>.from(id == null ? await _post('/needs', body) : await _put('/needs/$id', body)),
    );
  }

  Future<void> deleteNeedDraft(String id) => _delete('/needs/$id');

  Future<StockNeed> sendNeed(String id) async =>
      StockNeed.fromMap(Map<String, dynamic>.from(await _post('/needs/$id/send', {})));

  /// decisions : [{lineId, decision: granted|reduced|refused, quantity?, note?}]
  Future<StockNeed> validateNeed(String id, {required List<Map<String, dynamic>> decisions, String? comment}) async =>
      StockNeed.fromMap(
        Map<String, dynamic>.from(await _post('/needs/$id/validate', {'decisions': decisions, 'comment': comment})),
      );

  // --- Lieux de stockage ---------------------------------------------------------------
  Future<List<StockLocation>> locations({String? type, bool includeInactive = false}) async => _list(
    await _get('/locations', {if (type != null) 'type': type, if (includeInactive) 'includeInactive': 'true'}),
  ).map(StockLocation.fromMap).toList();

  Future<void> saveLocation({String? id, required Map<String, dynamic> body}) async =>
      id == null ? await _post('/locations', body) : await _put('/locations/$id', body);

  Future<void> setLocationActive(String id, bool active) => _patch('/locations/$id/active', {'active': '$active'});

  /// Ce qui est rangé dans un lieu (frigo ou magasin), article par article.
  Future<List<StockContentItem>> locationContents(String id) async {
    final res = Map<String, dynamic>.from(await _get('/locations/$id/contents'));
    return _list(res['items']).map(StockContentItem.fromMap).toList();
  }

  // --- Articles ------------------------------------------------------------------------
  Future<List<StockItem>> items({
    String? categoryId,
    String? q,
    bool includeInactive = false,
    bool low = false,
  }) async => _list(
    await _get('/items', {
      if (low) 'low': 'true',
      if (categoryId != null) 'categoryId': categoryId,
      if (q != null && q.trim().isNotEmpty) 'q': q.trim(),
      if (includeInactive) 'includeInactive': 'true',
    }),
  ).map(StockItem.fromMap).toList();

  Future<StockItem> saveItem({String? id, required Map<String, dynamic> body}) async => StockItem.fromMap(
    Map<String, dynamic>.from(id == null ? await _post('/items', body) : await _put('/items/$id', body)),
  );

  /// Supprime un article (refusé s'il est en stock ou dans une opération en cours). Vrai si
  /// l'article a un historique : il disparaît des listes mais reste dans l'historique.
  Future<bool> deleteItem(String id) async =>
      (Map<String, dynamic>.from(await _delete('/items/$id'))['keptForHistory'] as bool?) ?? false;

  Future<void> setItemActive(String id, bool active) => _patch('/items/$id/active', {'active': '$active'});

  // --- Chaîne du froid (M6) ------------------------------------------------------------
  /// Frigos actifs avec leur relevé du jour [date] (AAAA-MM-JJ) et leurs lots à vérifier.
  Future<List<Fridge>> fridges(String date) async {
    final res = Map<String, dynamic>.from(await _get('/fridges', {'date': date}));
    return _list(res['fridges']).map(Fridge.fromMap).toList();
  }

  /// Enregistre le relevé d'un ou plusieurs frigos ; renvoie les frigos hors plage.
  Future<List<String>> saveReadings(String date, List<Map<String, dynamic>> readings) async {
    final res = Map<String, dynamic>.from(await _post('/fridges/readings', {'date': date, 'readings': readings}));
    return _list(res['results']).where((r) => r['status'] != 'ok').map((r) => r['name'] as String).toList();
  }

  /// Historique d'un frigo, du plus récent au plus ancien.
  Future<(int total, int outOfRange7d, List<FridgeReading>)> fridgeReadings(
    String id, {
    int skip = 0,
    int limit = 30,
  }) async {
    final res = Map<String, dynamic>.from(await _get('/fridges/$id/readings', {'skip': '$skip', 'limit': '$limit'}));
    return (
      (res['total'] as num).toInt(),
      (res['outOfRange7d'] as num).toInt(),
      _list(res['items']).map(FridgeReading.fromMap).toList(),
    );
  }

  /// Lots d'un frigo marqués « à vérifier » après un écart de température.
  Future<List<Map<String, dynamic>>> lotsToCheck(String id) async => _list(await _get('/fridges/$id/lots-to-check'));

  /// Le magasinier confirme que les vaccins du frigo sont bons : ils redeviennent livrables.
  Future<int> confirmLots(String id) async =>
      ((await _post('/fridges/$id/lots-checked', const {})) as Map)['checked'] as int;

  // --- Réceptions (M2) -------------------------------------------------------------------
  /// Réceptions d'un statut (pending | refused | validated) et le nombre par statut.
  Future<(int total, Map<String, int> counts, List<StockReception> items)> receptions(
    String status, {
    int skip = 0,
    int limit = 30,
  }) async {
    final res = Map<String, dynamic>.from(
      await _get('/receptions', {'status': status, 'skip': '$skip', 'limit': '$limit'}),
    );
    final counts = Map<String, dynamic>.from(res['counts'] as Map);
    return (
      (res['total'] as num).toInt(),
      counts.map((k, v) => MapEntry(k, (v as num).toInt())),
      _list(res['items']).map(StockReception.fromMap).toList(),
    );
  }

  Future<StockReception> reception(String id) async =>
      StockReception.fromMap(Map<String, dynamic>.from(await _get('/receptions/$id')));

  /// Crée (id null) ou corrige / renvoie une réception ; elle part « à valider ».
  Future<StockReception> saveReception({
    String? id,
    String? deliveryNote,
    String? note,
    required List<ReceptionLine> lines,
  }) async {
    final body = {'deliveryNote': deliveryNote, 'note': note, 'lines': lines.map((l) => l.toBody()).toList()};
    return StockReception.fromMap(
      Map<String, dynamic>.from(id == null ? await _post('/receptions', body) : await _put('/receptions/$id', body)),
    );
  }

  /// Valider : un coût unitaire en FCFA par ligne (dans l'ordre des lignes) ; le stock entre aussitôt.
  Future<StockReception> validateReception(String id, String? comment, List<double> unitCosts) async =>
      StockReception.fromMap(
        Map<String, dynamic>.from(
          await _post('/receptions/$id/validate', {
            'comment': comment,
            'costs': [
              for (var i = 0; i < unitCosts.length; i++) {'index': i, 'unitCost': unitCosts[i]},
            ],
          }),
        ),
      );

  Future<StockReception> refuseReception(String id, String reason) async =>
      StockReception.fromMap(Map<String, dynamic>.from(await _post('/receptions/$id/refuse', {'reason': reason})));

  /// Historique des entrées en stock (réceptions validées), filtrable.
  Future<(int total, List<StockEntry> items)> entries({
    String? categoryId,
    String? month,
    int skip = 0,
    int limit = 30,
  }) async {
    final uri = Uri.parse('$_root/stock/entries').replace(
      queryParameters: {
        if (categoryId != null) 'categoryId': categoryId,
        if (month != null) 'month': month,
        'skip': '$skip',
        'limit': '$limit',
      },
    );
    final res = Map<String, dynamic>.from(_decode(await http.get(uri, headers: _headers)));
    return ((res['total'] as num).toInt(), _list(res['items']).map(StockEntry.fromMap).toList());
  }

  // --- Fiche de stock et déplacements (M3) ------------------------------------------------
  /// Article et ses lots lieu par lieu.
  Future<(StockItem item, List<StockLotPlace> lots)> itemSheet(String id) async {
    final res = Map<String, dynamic>.from(await _get('/items/$id/sheet'));
    return (
      StockItem.fromMap(Map<String, dynamic>.from(res['item'])),
      _list(res['lots']).map(StockLotPlace.fromMap).toList(),
    );
  }

  /// Mouvements de l'article (du plus récent au plus ancien) avec le solde après chacun.
  Future<(int total, List<StockMovement> items)> itemMovements(
    String id, {
    int skip = 0,
    int limit = 30,
    DateTime? from,
    DateTime? to,
  }) async {
    final (total, items, _, _) = await itemMovementsPeriod(id, skip: skip, limit: limit, from: from, to: to);
    return (total, items);
  }

  /// Mouvements d'une période (dates incluses) avec le stock au début (opening, connu sur la
  /// dernière page) et à la fin (closing) de la période.
  Future<(int total, List<StockMovement> items, double? opening, double closing)> itemMovementsPeriod(
    String id, {
    int skip = 0,
    int limit = 30,
    DateTime? from,
    DateTime? to,
  }) async {
    String d(DateTime x) => DateFormat('yyyy-MM-dd').format(x);
    final res = Map<String, dynamic>.from(
      await _get('/items/$id/movements', {
        'skip': '$skip',
        'limit': '$limit',
        if (from != null) 'dateFrom': d(from),
        if (to != null) 'dateTo': d(to),
      }),
    );
    return (
      (res['total'] as num).toInt(),
      _list(res['items']).map(StockMovement.fromMap).toList(),
      (res['opening'] as num?)?.toDouble(),
      (res['closing'] as num? ?? 0).toDouble(),
    );
  }

  // --- Suivi et alertes (M8) -----------------------------------------------------------------
  /// Ce qui attend quelqu'un (chiffres des cartes de l'accueil).
  Future<Map<String, int>> todo() async => Map<String, dynamic>.from(
    await _get('/todo', {if (_flowFarms != null) 'farmIds': _flowFarms!}),
  ).map((k, v) => MapEntry(k, (v as num).toInt()));

  /// Ligne accordée : crée sa livraison « à expédier » vers le bâtiment choisi.
  Future<StockNeed> deliverNeedLine(String needId, String lineId, {required String farmId}) async => StockNeed.fromMap(
    Map<String, dynamic>.from(await _post('/needs/$needId/lines/$lineId/delivery', {'farmId': farmId})),
  );

  /// Journal de toutes les actions du module : filtres, tri et pagination côté serveur.
  Future<(int total, List<StockJournalEntry> items)> journal({
    String? type,
    String? action,
    String? user,
    String? search,
    DateTime? from,
    DateTime? to,
    String sort = 'date_desc',
    int skip = 0,
    int limit = 20,
  }) async {
    final day = DateFormat('yyyy-MM-dd');
    final res = Map<String, dynamic>.from(
      await _get('/journal', {
        'sort': sort,
        'skip': '$skip',
        'limit': '$limit',
        if (type != null) 'type': type,
        if (action != null) 'action': action,
        if (user != null && user.trim().isNotEmpty) 'performedBy': user.trim(),
        if (search != null && search.trim().isNotEmpty) 'q': search.trim(),
        if (from != null) 'dateFrom': day.format(from),
        if (to != null) 'dateTo': day.format(to),
      }),
    );
    return ((res['total_count'] as num).toInt(), _list(res['data']).map(StockJournalEntry.fromMap).toList());
  }

  Future<(Map<String, int>, List<StockAlert>)> alerts() async {
    final res = Map<String, dynamic>.from(await _get('/alerts'));
    return (
      Map<String, dynamic>.from(res['counts']).map((k, v) => MapEntry(k, (v as num).toInt())),
      _list(res['items']).map(StockAlert.fromMap).toList(),
    );
  }

  Future<(int, Map<String, int>, List<StockLotUsage>)> lotsUsage({
    String? categoryId,
    String? itemId,
    String? state,
    int skip = 0,
    int limit = 50,
  }) async {
    final res = Map<String, dynamic>.from(
      await _get('/lots-usage', {
        if (categoryId != null) 'categoryId': categoryId,
        if (itemId != null) 'itemId': itemId,
        if (state != null) 'state': state,
        'skip': '$skip',
        'limit': '$limit',
      }),
    );
    return (
      (res['total'] as num).toInt(),
      Map<String, dynamic>.from(res['counts']).map((k, v) => MapEntry(k, (v as num).toInt())),
      _list(res['items']).map(StockLotUsage.fromMap).toList(),
    );
  }

  Future<StockLotUsage> lotDetail(String itemId, String lotNumber) async => StockLotUsage.fromMap(
    Map<String, dynamic>.from(await _get('/lots-usage/detail', {'itemId': itemId, 'lotNumber': lotNumber})),
  );

  /// Déplace tout ou partie d'un lot vers un autre lieu (stock total inchangé).
  Future<void> moveLot({required String lotId, required String toLocationId, required double quantity, String? note}) =>
      _post('/moves', {'lotId': lotId, 'toLocationId': toLocationId, 'quantity': quantity, 'note': note});

  // --- Photos (module de fichiers du serveur) ------------------------------------------
  /// Envoie une photo d'article ; renvoie son id de fichier.
  Future<String> uploadPhoto(Uint8List bytes, String filename) async {
    final req = http.MultipartRequest('POST', Uri.parse('$_root/files'))
      ..headers['X-Actor'] = _actor
      ..fields['folder'] = 'stock-items'
      ..files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename));
    final res = await http.Response.fromStream(await req.send());
    return (_decode(res) as Map)['id'] as String;
  }

  String photoUrl(String fileId) => '$_root/files/$fileId';
}
