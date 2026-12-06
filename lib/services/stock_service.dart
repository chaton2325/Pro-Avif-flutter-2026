import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../models/stock.dart';
import 'mongo_service.dart';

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

  // --- Fournisseurs --------------------------------------------------------------------
  Future<List<StockSupplier>> suppliers({bool includeInactive = false}) async => _list(
    await _get('/suppliers', {if (includeInactive) 'includeInactive': 'true'}),
  ).map(StockSupplier.fromMap).toList();

  /// Crée (id null) ou modifie un fournisseur ; renvoie la fiche (pour la choisir aussitôt).
  Future<StockSupplier> saveSupplier({String? id, required String name, String? phone, String? note}) async {
    final body = {'name': name, 'phone': phone, 'note': note};
    return StockSupplier.fromMap(
      Map<String, dynamic>.from(id == null ? await _post('/suppliers', body) : await _put('/suppliers/$id', body)),
    );
  }

  Future<void> setSupplierActive(String id, bool active) => _patch('/suppliers/$id/active', {'active': '$active'});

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
  Future<List<StockItem>> items({String? categoryId, String? q, bool includeInactive = false, bool low = false}) async =>
      _list(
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
    String? supplierId,
    String? deliveryNote,
    String? note,
    required List<ReceptionLine> lines,
  }) async {
    final body = {
      'supplierId': supplierId,
      'deliveryNote': deliveryNote,
      'note': note,
      'lines': lines.map((l) => l.toBody()).toList(),
    };
    return StockReception.fromMap(
      Map<String, dynamic>.from(id == null ? await _post('/receptions', body) : await _put('/receptions/$id', body)),
    );
  }

  Future<StockReception> validateReception(String id, String? comment) async =>
      StockReception.fromMap(Map<String, dynamic>.from(await _post('/receptions/$id/validate', {'comment': comment})));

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
  Future<(int total, List<StockMovement> items)> itemMovements(String id, {int skip = 0, int limit = 30}) async {
    final res = Map<String, dynamic>.from(await _get('/items/$id/movements', {'skip': '$skip', 'limit': '$limit'}));
    return ((res['total'] as num).toInt(), _list(res['items']).map(StockMovement.fromMap).toList());
  }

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
