import 'dart:async';
import 'package:flutter/widgets.dart';
import '../models/access.dart';
import 'access_service.dart';
import 'mongo_service.dart';

/// Permissions du compte connecté, tirées du module « Accès & permissions »
/// (GET /access/effective/...). Les écrans d'accueil l'écoutent : dès qu'un admin accorde
/// ou retire une permission, le bouton correspondant apparaît ou disparaît tout seul —
/// rafraîchi toutes les 20 s tant que l'app est ouverte, et au retour au premier plan.
///
/// Si le serveur ne répond pas (ou n'a pas encore le module), [ready] reste false et les
/// écrans gardent leur comportement d'avant (role, canCreateEggShipments) : rien ne casse.
class PermissionService extends ChangeNotifier with WidgetsBindingObserver {
  PermissionService._();
  static final PermissionService instance = PermissionService._();

  static const _refreshEvery = Duration(seconds: 20);

  String? _accountType;
  String? _accountId;
  EffectiveAccess? _access;
  Timer? _timer;
  bool _observing = false;

  bool get ready => _access != null;
  EffectiveAccess? get access => _access;

  /// À appeler juste après la connexion. Ne lève jamais : en cas d'échec, [ready] = false.
  Future<void> start({required String accountType, required String accountId}) async {
    _accountType = accountType;
    _accountId = accountId;
    _access = null;
    await refresh();
    _timer?.cancel();
    _timer = Timer.periodic(_refreshEvery, (_) => refresh());
    if (!_observing) {
      WidgetsBinding.instance.addObserver(this);
      _observing = true;
    }
  }

  void stop() {
    if (_accountId == null && _timer == null) return; // déjà arrêté
    _timer?.cancel();
    _timer = null;
    _accountType = null;
    _accountId = null;
    _access = null;
    if (_observing) {
      WidgetsBinding.instance.removeObserver(this);
      _observing = false;
    }
    notifyListeners();
  }

  Future<void> refresh() async {
    final type = _accountType, id = _accountId;
    if (type == null || id == null) return;
    try {
      final next = await AccessService.instance.effective(
        AccessAccount(id: id, name: '', accountType: type, isActive: true),
      );
      if (type != _accountType || id != _accountId) return; // déconnecté entre-temps
      if (_signature(next) != _signature(_access)) {
        _access = next;
        notifyListeners();
      }
    } catch (_) {
      // Serveur injoignable ou ancien backend : on garde l'état connu.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
  }

  /// Vrai si la permission est accordée (sur cette ferme / usine si précisée).
  /// [fallback] est utilisé tant que les permissions n'ont pas pu être chargées.
  bool can(String key, {String? farmId, String? usineId, bool fallback = false}) {
    final a = _access;
    if (a == null) return fallback;
    return a.can(key, farmId: farmId, usineId: usineId);
  }

  /// Vrai si au moins une des permissions est accordée.
  bool canAny(Iterable<String> keys, {String? farmId, bool fallback = false}) {
    if (_access == null) return fallback;
    return keys.any((k) => can(k, farmId: farmId));
  }

  /// Fermes sur lesquelles la permission vaut (null = toutes).
  List<String>? farmsFor(String key) {
    final a = _access;
    if (a == null) return null;
    for (final p in a.permissions) {
      if (p.key == key) return p.all ? null : p.farmIds;
    }
    return const [];
  }

  /// Administrateur de l'application (rôle admin) : seul à voir les quantités en stock
  /// quand on saisit des besoins ou une demande de matériel.
  bool get isAdmin => MongoService().currentUser?.role == 'admin';

  /// Voir les quantités en stock en saisissant une demande ou des besoins : l'admin, ou un
  /// compte à qui on a accordé stock.quantites.
  /// Historique des sorties de tous les bâtiments.
  bool get canSeeExits => isAdmin || can('stock.sorties');

  bool get canSeeStockQty => isAdmin || can('stock.quantites');

  /// Réceptionner au magasin un retour d'un bâtiment (« En route ») : il entre dans le stock.
  bool get canReceiveReturn => isAdmin || can('stock.recevoir_retour');

  /// Historique « Déjà utilisé » de tous les bâtiments (avec le filtre par bâtiment) : l'admin,
  /// ou un compte à qui on a accordé stock.utilisations — même s'il est rattaché à un bâtiment.
  bool get canSeeUsage => isAdmin || can('stock.utilisations');

  /// Travail du magasin central (expédier, réceptionner les retours, valider les besoins) : il porte
  /// sur TOUS les bâtiments, même si le compte est rattaché à quelques-uns. Sans ça, un
  /// expéditeur rattaché à 2 bâtiments ne verrait que leurs livraisons.
  bool get stockCentral =>
      isAdmin ||
      canAny([
        'stock.besoins.valider',
        'stock.envoi_direct',
        'stock.expedier',
        // PAS stock.livrer : un chef de bâtiment l'a pour faire partir SON matériel ; rattaché à
        // un bâtiment, il ne doit voir que les envois qui le concernent.
        'stock.recevoir_retour',
        'stock.inventaire.valider',
      ]);

  /// Créer une expédition vers un bâtiment sans liste des besoins.
  bool get canCreateShipment => isAdmin || can('stock.envoi_direct');

  /// Bâtiments auxquels le compte connecté est rattaché (voir Accès & permissions) : il ne
  /// voit et ne demande que pour ceux-là. null = aucune restriction (super admin, ou compte
  /// rattaché à aucun bâtiment). Tant que les permissions ne sont pas chargées : sa ferme.
  List<String>? get attachedFarmIds {
    final u = MongoService().currentUser;
    if (u?.role == 'admin') return null;
    final ids = _access?.farmIds ?? [if (u?.farmId != null) u!.farmId!];
    return ids.isEmpty ? null : ids;
  }

  /// Garde seulement les bâtiments que le compte a le droit de voir.
  List<T> visibleFarms<T>(List<T> farms, String? Function(T) idOf) {
    final only = attachedFarmIds;
    return only == null ? farms : farms.where((f) => only.contains(idOf(f))).toList();
  }

  String _signature(EffectiveAccess? a) => a == null
      ? ''
      : '${(a.permissions.map((p) => '${p.key}:${p.all}:${p.farmIds.join(',')}:${p.usineIds.join(',')}').toList()..sort()).join('|')}'
            '#${a.farmIds.join(',')}';
}
