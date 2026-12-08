import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/stock.dart';
import '../../services/permission_service.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/blocking_loader.dart';
import '../../widgets/stock_widgets.dart';
import 'stock_delivery_detail_screen.dart';
import 'stock_delivery_form_screen.dart';
import 'stock_request_screen.dart';
import 'stock_settings_screen.dart' show showStockDriverSheet;

/// Livraisons aux bâtiments (maquette écrans 09 et 24) : À EXPÉDIER (demandes, y compris celles
/// des listes des besoins validées — l'expéditeur, stock.expedier, choisit lot et chauffeur),
/// EN ROUTE (le bâtiment confirme l'arrivée — stock.recevoir), REÇUES, ÉCARTS et ANNULÉES.
/// stock.livrer crée les demandes et corrige une erreur par un retour.
class StockDeliveriesScreen extends StatefulWidget {
  final bool isAdmin;
  final String? farmId; // « Mes demandes » : seulement ce bâtiment
  final String? farmName;

  const StockDeliveriesScreen({super.key, this.isAdmin = false, this.farmId, this.farmName});

  @override
  State<StockDeliveriesScreen> createState() => _StockDeliveriesScreenState();
}

class _StockDeliveriesScreenState extends State<StockDeliveriesScreen> with SingleTickerProviderStateMixin {
  static const _tabsKeys = ['to_prevalidate', 'pending', 'in_transit', 'received', 'gaps', 'cancelled,refused'];
  static const _page = 30;
  final _api = StockService.instance;
  late final TabController _tabs = TabController(length: _tabsKeys.length, vsync: this);
  final Map<String, List<StockDelivery>> _items = {};
  final Map<String, int> _totals = {};
  Map<String, int> _counts = {};
  final Set<String> _loadingMore = {};
  String? _error;

  bool get _canDeliver => widget.isAdmin || PermissionService.instance.can('stock.livrer');
  bool get _canReceive => widget.isAdmin || PermissionService.instance.can('stock.recevoir');
  bool get _canShip => widget.isAdmin || PermissionService.instance.can('stock.expedier');

  /// Valider (ou refuser) une demande de matériel : prévalider, ou valider les besoins.
  bool get _canPrevalidate =>
      widget.isAdmin || PermissionService.instance.canAny(['stock.prevalider', 'stock.besoins.valider']);
  bool get _canRequest => _canDeliver || PermissionService.instance.can('stock.demander');

  /// Compte rattaché à des bâtiments : la liste ne montre que les leurs (filtre du service).
  bool get _mine =>
      widget.farmId != null ||
      (!widget.isAdmin &&
          !PermissionService.instance.stockCentral &&
          PermissionService.instance.attachedFarmIds != null);

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<(int, Map<String, int>, List<StockDelivery>)> _fetch(String key, {int skip = 0}) => key == 'gaps'
      ? _api.deliveries(gaps: true, farmId: widget.farmId, skip: skip, limit: _page)
      : _api.deliveries(status: key, farmId: widget.farmId, skip: skip, limit: _page);

  Future<void> _loadAll() async {
    try {
      final res = await Future.wait(_tabsKeys.map((k) => _fetch(k)));
      if (!mounted) return;
      setState(() {
        for (var i = 0; i < _tabsKeys.length; i++) {
          final (total, counts, items) = res[i];
          _items[_tabsKeys[i]] = items;
          _totals[_tabsKeys[i]] = total;
          _counts = counts;
        }
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _more(String key) async {
    if (_loadingMore.contains(key)) return; // pas de double chargement
    setState(() => _loadingMore.add(key));
    try {
      final (total, counts, items) = await _fetch(key, skip: _items[key]!.length);
      if (mounted) {
        setState(() {
          _items[key]!.addAll(items);
          _totals[key] = total;
          _counts = counts;
        });
      }
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    } finally {
      if (mounted) setState(() => _loadingMore.remove(key));
    }
  }

  Future<void> _new() async {
    final created = await Navigator.push<List<StockDelivery>>(
      context,
      MaterialPageRoute(
        builder: (_) => StockDeliveryFormScreen(initialFarmId: widget.farmId, lockFarm: widget.farmId != null),
      ),
    );
    if (created == null || created.isEmpty || !mounted) return;
    stockSnack(context, stockRequestSentText(created), ok: true);
    _tabs.animateTo(0);
    _loadAll();
  }

  Future<void> _open(StockDelivery d) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => StockDeliveryDetailScreen(
          deliveryId: d.id,
          canReceive: _canReceive,
          canReturn: _canDeliver,
          canShip: _canShip,
          canPrevalidate: _canPrevalidate,
        ),
      ),
    );
    if (changed == true && mounted) _loadAll();
  }

  /// Regroupe (dans l'ordre d'apparition) : par liste des besoins si [byNeed] (À expédier), sinon
  /// par demande de matériel (DM-…) ; un matériel seul reste seul.
  List<({String? needNumber, List<StockDelivery> items})> _group(List<StockDelivery> items, {bool byNeed = false}) {
    final out = <({String? needNumber, List<StockDelivery> items})>[];
    final index = <String, int>{};
    for (final d in items) {
      final key = byNeed && d.needNumber != null
          ? 'n:${d.needNumber}'
          : (d.requestId != null ? 'r:${d.requestId}' : null);
      if (key == null) {
        out.add((needNumber: null, items: [d]));
      } else if (index.containsKey(key)) {
        out[index[key]!].items.add(d);
      } else {
        index[key] = out.length;
        out.add((needNumber: key.startsWith('n:') ? d.needNumber : null, items: [d]));
      }
    }
    return out;
  }

  Future<void> _openRequest(StockDelivery first) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => StockRequestScreen(
          requestId: first.requestId!,
          requestNumber: first.requestNumber,
          canPrevalidate: _canPrevalidate,
          canShip: _canShip,
          canReceive: _canReceive,
          open: (d) => Navigator.push<bool>(
            context,
            MaterialPageRoute(
              builder: (_) => StockDeliveryDetailScreen(
                deliveryId: d.id,
                canReceive: _canReceive,
                canReturn: _canDeliver,
                canShip: _canShip,
                canPrevalidate: _canPrevalidate,
              ),
            ),
          ),
        ),
      ),
    );
    if (changed == true && mounted) _loadAll();
  }

  /// Une carte par groupe : liste des besoins, demande de plusieurs matériels, ou matériel seul.
  Widget _groupCard(({String? needNumber, List<StockDelivery> items}) g, String key) {
    if (g.needNumber != null) return _needCard(g.needNumber!, g.items);
    final first = g.items.first;
    if (first.requestId != null && (g.items.length > 1 || (key == 'to_prevalidate' && _canPrevalidate))) {
      return stockRequestCard(
        g.items,
        onTap: () => _openRequest(first),
        action: key == 'to_prevalidate' && _canPrevalidate
            ? 'Ouvrir pour valider ou refuser ›'
            : key == 'pending' && _canShip
            ? 'Ouvrir pour expédier ›'
            : key == 'in_transit' && _canReceive
            ? 'Ouvrir pour réceptionner ›'
            : null,
      );
    }
    return stockDeliveryCard(first, onTap: () => _open(first));
  }

  Future<void> _openNeed(String needNumber) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => _NeedShipScreen(
          needNumber: needNumber,
          farmId: widget.farmId,
          canShip: _canShip,
          open: (d) => Navigator.push<bool>(
            context,
            MaterialPageRoute(
              builder: (_) => StockDeliveryDetailScreen(
                deliveryId: d.id,
                canReceive: _canReceive,
                canReturn: _canDeliver,
                canShip: _canShip,
                canPrevalidate: _canPrevalidate,
              ),
            ),
          ),
        ),
      ),
    );
    if (changed == true && mounted) _loadAll();
  }

  /// Carte d'une liste des besoins à expédier : tous ses produits, un appui pour les expédier.
  Widget _needCard(String needNumber, List<StockDelivery> items) {
    const blue = Color(0xFF1E5A96);
    final farms = {for (final d in items) d.farmName}.toList()..sort();
    final shown = items.take(5).toList();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _openNeed(needNumber),
          child: Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFBCD3EC), width: 1.5),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Icon(Icons.checklist_rounded, color: blue, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: 'Besoins $needNumber',
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                            TextSpan(
                              text: '  ·  ${items.length} produit${items.length > 1 ? 's' : ''}',
                              style: const TextStyle(color: StockColors.muted, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                        style: const TextStyle(fontSize: 15),
                      ),
                    ),
                    const StockTag('À EXPÉDIER', background: Color(0xFFEAF2FB), foreground: blue),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 2, bottom: 8),
                  child: Text(
                    '🏠 ${farms.join(', ')}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: StockColors.muted),
                  ),
                ),
                for (final d in shown)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        StockPhoto(fileId: d.photoFileId, fallback: d.categoryIcon, size: 30),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            farms.length > 1 ? '${d.itemName} → ${d.farmName}' : d.itemName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                        Text(
                          '${stockQty(d.requestedQuantity)} ${d.unit}',
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800, color: blue),
                        ),
                      ],
                    ),
                  ),
                if (items.length > shown.length)
                  Padding(
                    padding: const EdgeInsets.only(left: 40, bottom: 4),
                    child: Text(
                      '+ ${items.length - shown.length} autre(s) produit(s)',
                      style: const TextStyle(fontSize: 12.5, color: blue, fontWeight: FontWeight.w700),
                    ),
                  ),
                const Divider(height: 16),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    _canShip ? 'Ouvrir pour expédier ›' : 'Voir la liste ›',
                    style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: blue),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    String tab(String label, String k) => _counts[k] == null ? label : '$label (${_counts[k]})';
    return Scaffold(
      backgroundColor: StockColors.surface,
      appBar: AppBar(
        backgroundColor: StockColors.tealDark,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              !_mine ? 'Livraisons' : 'Mes demandes de matériel',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            Text(
              !_mine
                  ? 'Sorties vers les bâtiments'
                  : (widget.farmName ??
                        ((PermissionService.instance.attachedFarmIds?.length ?? 1) > 1
                            ? 'Mes bâtiments'
                            : 'Mon bâtiment')),
              style: const TextStyle(fontSize: 12, color: Colors.white70),
            ),
          ],
        ),
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          labelStyle: const TextStyle(fontWeight: FontWeight.w700),
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: [
            Tab(text: tab('À prévalider', 'to_prevalidate')),
            Tab(text: tab('À expédier', 'pending')),
            Tab(text: tab('En route', 'in_transit')),
            Tab(text: tab('Reçues', 'received')),
            Tab(text: tab('Écarts', 'gaps')),
            Tab(text: 'Annulées / refusées'),
          ],
        ),
      ),
      floatingActionButton: _canRequest
          ? FloatingActionButton.extended(
              backgroundColor: StockColors.teal,
              foregroundColor: Colors.white,
              onPressed: _new,
              icon: const Icon(Icons.local_shipping_outlined),
              label: Text(widget.farmId == null ? 'Demander une livraison' : 'Demander du matériel'),
            )
          : null,
      body: _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!, style: const TextStyle(color: Color(0xFF9B1C1C))),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: _loadAll, child: const Text('Réessayer')),
                ],
              ),
            )
          : _items.isEmpty
          ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
          : TabBarView(controller: _tabs, children: [for (final k in _tabsKeys) _list(k)]),
    );
  }

  Widget _list(String key) {
    final items = _items[key] ?? [];
    final empty = switch (key) {
      'to_prevalidate' => 'Aucune demande à prévalider.',
      'pending' => 'Aucune demande prévalidée à expédier.',
      'cancelled,refused' => 'Aucune demande annulée ou refusée.',
      'in_transit' => 'Aucune livraison en route.',
      'received' => 'Aucune livraison reçue.',
      _ => 'Aucun écart entre envoyé et reçu.',
    };
    return RefreshIndicator(
      color: StockColors.teal,
      onRefresh: _loadAll,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 96),
        children: [
          if (key == 'to_prevalidate' && _canPrevalidate && items.isNotEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: Text(
                'Touchez une demande pour la valider : pour chaque matériel, tout, moins, ou refuser.',
                style: TextStyle(fontSize: 12.5, color: StockColors.muted, height: 1.35),
              ),
            ),
          if (key == 'pending' && _canShip && items.isNotEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: Text(
                'Touchez une demande prévalidée pour choisir le lot et le chauffeur, puis valider l\'expédition.',
                style: TextStyle(fontSize: 12.5, color: StockColors.muted, height: 1.35),
              ),
            ),
          if (key == 'in_transit' && _canReceive && items.isNotEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: Text(
                'Touchez une livraison arrivée au bâtiment pour confirmer la quantité reçue et son état.',
                style: TextStyle(fontSize: 12.5, color: StockColors.muted, height: 1.35),
              ),
            ),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 60),
              child: Text(
                empty,
                textAlign: TextAlign.center,
                style: const TextStyle(color: StockColors.muted),
              ),
            ),
          // Une carte par demande : les matériels d'une même demande (DM-…) ensemble ; à expédier,
          // ceux d'une même liste des besoins ensemble.
          for (final g in _group(items, byNeed: key == 'pending')) _groupCard(g, key),
          if (items.length < (_totals[key] ?? 0))
            Center(
              child: OutlinedButton.icon(
                onPressed: _loadingMore.contains(key) ? null : () => _more(key),
                icon: _loadingMore.contains(key)
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: StockColors.teal),
                      )
                    : const Icon(Icons.expand_more_rounded),
                label: Text('Voir plus (${(_totals[key] ?? 0) - items.length})'),
              ),
            ),
        ],
      ),
    );
  }
}

/// Carte d'une livraison (maquette écran 09) : article → bâtiment, lot, lieu, date, chauffeur,
/// quantité et état (EN ROUTE / REÇU / ÉCART).
(String, Color, Color) stockDeliveryStatus(StockDelivery d) => d.toPrevalidate
    ? ('À PRÉVALIDER', const Color(0xFFF3ECFB), const Color(0xFF6A3FA0))
    : d.pending
    ? ('À EXPÉDIER', const Color(0xFFEAF2FB), const Color(0xFF1E5A96))
    : d.refused
    ? ('REFUSÉE', const Color(0xFFFBE9E9), const Color(0xFF9B1C1C))
    : d.cancelled
    ? ('ANNULÉE', const Color(0xFFF3F3F1), StockColors.muted)
    : d.inTransit
    ? ('EN ROUTE', StockColors.warnTint, StockColors.warn)
    : d.gap > 0
    ? ('ÉCART', const Color(0xFFFBE9E9), const Color(0xFF9B1C1C))
    : ('REÇU', StockColors.okTint, StockColors.ok);

Widget stockDeliveryCard(StockDelivery d, {VoidCallback? onTap}) {
  final (tag, bg, fg) = stockDeliveryStatus(d);
  final lot = !d.shipped || d.lotNumber == 'SANS-LOT' ? null : 'Lot ${d.lotNumber}';
  return Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: StockColors.border),
          ),
          child: Row(
            children: [
              StockPhoto(fileId: d.photoFileId, fallback: d.categoryIcon, size: 44),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${d.itemName} → ${d.farmName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                    ),
                    Text(
                      [
                        if (lot != null) lot,
                        if (d.shipped) '${d.fromFridge ? '❄ ' : ''}${d.fromLocationName}',
                        if (d.needNumber != null) 'besoins ${d.needNumber}',
                        if (d.requestNumber != null) 'demande ${d.requestNumber}',
                        if (d.createdAt != null) DateFormat('dd/MM').format(d.createdAt!),
                        if (d.driverName != null) '🚚 ${d.driverName}',
                      ].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: StockColors.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    d.shipped
                        ? '−${stockQty(d.quantity)} ${d.unit}'
                        : d.askedQuantity != null
                        ? '${stockQty(d.requestedQuantity)} / ${stockQty(d.askedQuantity!)} ${d.unit}'
                        : '${stockQty(d.requestedQuantity)} ${d.unit}',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  StockTag(tag, background: bg, foreground: fg),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Une demande (liste des besoins) à expédier EN UNE FOIS : un seul chauffeur, un lot proposé
/// pour chaque produit (celui qui périme le plus tôt et qui a toute la quantité), modifiable,
/// puis un seul bouton « Expédier toute la demande ». Tout part ou rien ne part. Les produits
/// déjà partis sont listés en bas. Renvoie (pop) true si quelque chose a été expédié.
class _NeedShipScreen extends StatefulWidget {
  final String needNumber;
  final String? farmId;
  final bool canShip;
  final Future<bool?> Function(StockDelivery) open;

  const _NeedShipScreen({required this.needNumber, required this.open, this.farmId, this.canShip = false});

  @override
  State<_NeedShipScreen> createState() => _NeedShipScreenState();
}

class _NeedShipScreenState extends State<_NeedShipScreen> {
  static const _blue = Color(0xFF1E5A96);
  static const _red = Color(0xFF9B1C1C);
  final _api = StockService.instance;
  List<StockDelivery>? _todo;
  List<StockDelivery> _done = [];
  final Map<String, List<StockLotPlace>> _lots = {}; // itemId → lots en stock
  final Map<String, StockLotPlace?> _choice = {}; // deliveryId → lot choisi
  List<StockDriver> _drivers = [];
  String? _driverId;
  bool _hand = false;
  String? _error;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([
        _api.deliveries(status: 'pending', farmId: widget.farmId, limit: 100),
        _api.deliveries(status: 'in_transit,received', farmId: widget.farmId, limit: 100),
      ]);
      bool mine(StockDelivery d) => d.needNumber == widget.needNumber;
      final todo = r[0].$3.where(mine).toList()..sort((a, b) => a.farmName.compareTo(b.farmName));
      final done = r[1].$3.where(mine).toList();
      final drivers = widget.canShip && todo.isNotEmpty ? await _api.drivers() : <StockDriver>[];
      final lots = <String, List<StockLotPlace>>{};
      if (widget.canShip) {
        for (final id in {for (final d in todo) d.itemId}) {
          lots[id] = (await _api.itemSheet(id)).$2;
        }
      }
      if (!mounted) return;
      setState(() {
        _todo = todo;
        _done = done;
        _drivers = drivers.where((x) => x.isActive).toList();
        _lots
          ..clear()
          ..addAll(lots);
        _choice.clear();
        _autoPick();
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  /// Ce qui reste dans un lot une fois servis les AUTRES produits qui l'ont choisi.
  double _left(StockLotPlace lot, {String? except}) {
    var used = 0.0;
    for (final d in _todo ?? <StockDelivery>[]) {
      if (d.id != except && _choice[d.id]?.lotId == lot.lotId) used += d.requestedQuantity;
    }
    return lot.quantity - used;
  }

  /// Pour chaque produit : le premier lot (péremption la plus proche) qui a toute la quantité.
  void _autoPick() {
    for (final d in _todo ?? <StockDelivery>[]) {
      _choice[d.id] = (_lots[d.itemId] ?? [])
          .where((l) => !l.toCheck && _left(l, except: d.id) >= d.requestedQuantity)
          .firstOrNull;
    }
  }

  String? _problemOf(StockDelivery d) {
    final lot = _choice[d.id];
    if (lot == null) {
      return (_lots[d.itemId] ?? []).isEmpty
          ? 'Plus aucun lot en stock pour ce produit'
          : 'Aucun lot n\'a les ${stockQty(d.requestedQuantity)} ${d.unit} : choisissez-en un';
    }
    if (lot.toCheck) return 'Ce lot est « à vérifier » : il ne peut pas sortir';
    if (_left(lot, except: d.id) < d.requestedQuantity) {
      return 'Le lot ${lot.lotNumber} n\'a pas assez pour tous les produits qui l\'utilisent';
    }
    return null;
  }

  Future<void> _changeLot(StockDelivery d) async {
    final lots = _lots[d.itemId] ?? [];
    final picked = await showModalBottomSheet<StockLotPlace>(
      context: context,
      isScrollControlled: true,
      backgroundColor: StockColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * .8),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
            children: [
              Text('Lot pour ${d.itemName}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              Text(
                'Il faut ${stockQty(d.requestedQuantity)} ${d.unit} → ${d.farmName}',
                style: const TextStyle(color: StockColors.muted),
              ),
              const SizedBox(height: 12),
              StockLotChooser(
                lots: lots,
                selectedLotId: _choice[d.id]?.lotId,
                unit: d.unit,
                onSelect: (l) => Navigator.pop(ctx, l),
              ),
            ],
          ),
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _choice[d.id] = picked);
  }

  Future<void> _newDriver() async {
    final created = await showStockDriverSheet(context);
    if (created == null || !mounted) return;
    setState(() {
      _drivers.add(created);
      _driverId = created.id;
      _hand = false;
    });
  }

  Future<void> _shipAll() async {
    final todo = _todo!;
    for (final d in todo) {
      final p = _problemOf(d);
      if (p != null) {
        stockSnack(context, '${d.itemName} → ${d.farmName} : $p');
        return;
      }
    }
    if (_driverId == null && !_hand) {
      stockSnack(context, 'Choisissez le chauffeur (ou « remis en main propre »)');
      return;
    }
    final driver = _drivers.where((x) => x.id == _driverId).firstOrNull;
    String lotName(StockLotPlace l) => l.lotNumber == 'SANS-LOT' ? 'sans n°' : 'lot ${l.lotNumber}';
    final ok = await stockConfirm(
      context,
      title: 'Expédier toute la demande ?',
      lines: [
        'Êtes-vous sûr de vouloir expédier en une fois les ${todo.length} produit(s) de ${widget.needNumber} :',
        for (final d in todo)
          '• ${stockQty(d.requestedQuantity)} ${d.unit} ${d.itemName} → ${d.farmName} '
              '(${lotName(_choice[d.id]!)}, ${_choice[d.id]!.locationName})',
        driver == null ? 'Remis en main propre (sans chauffeur)' : 'Chauffeur : ${driver.name}',
        'Tout sort du stock MAINTENANT et part « EN ROUTE ». Si un seul produit pose problème, rien ne part.',
      ],
      confirm: 'Oui, tout expédier',
    );
    if (!ok || !mounted) return;
    try {
      final shipped = await runBlocking(
        context,
        () => _api.shipDeliveries([
          for (final d in todo) (deliveryId: d.id, lotId: _choice[d.id]!.lotId),
        ], driverId: driver?.id),
      );
      if (!mounted) return;
      _changed = true;
      stockSnack(context, '${shipped.length} produit(s) expédié(s) : la demande est en route', ok: true);
      _load();
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final todo = _todo;
    final shipMode = widget.canShip && (todo?.isNotEmpty ?? false);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _changed);
      },
      child: Scaffold(
        backgroundColor: StockColors.surface,
        appBar: AppBar(
          backgroundColor: StockColors.tealDark,
          foregroundColor: Colors.white,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Besoins ${widget.needNumber}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
              const Text('Expédition de la demande', style: TextStyle(fontSize: 12, color: Colors.white70)),
            ],
          ),
        ),
        bottomNavigationBar: shipMode ? _shipBar(todo!) : null,
        body: _error != null
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _error!,
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: _red),
                      ),
                      const SizedBox(height: 12),
                      OutlinedButton(onPressed: _load, child: const Text('Réessayer')),
                    ],
                  ),
                ),
              )
            : todo == null
            ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
            : RefreshIndicator(
                color: StockColors.teal,
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                  children: [
                    _progress(todo),
                    if (todo.isEmpty) _allDone(),
                    if (shipMode) ...[
                      _step('1', 'Le chauffeur', 'Un seul chauffeur emporte toute la demande.'),
                      _driverBox(),
                      _step(
                        '2',
                        'Les produits et leurs lots',
                        'Un lot est proposé pour chaque produit (celui qui périme le plus tôt). '
                            'Touchez « Changer » si besoin. Les quantités accordées ne se modifient pas.',
                      ),
                    ] else if (todo.isNotEmpty)
                      _section('À EXPÉDIER', todo.length, _blue),
                    for (final farm in {for (final d in todo) d.farmName}) ...[
                      _farmHeader(farm, todo.where((d) => d.farmName == farm).length),
                      for (final d in todo.where((d) => d.farmName == farm)) _todoCard(d, todo.indexOf(d) + 1),
                    ],
                    if (_done.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      _section('DÉJÀ EXPÉDIÉS', _done.length, StockColors.ok),
                      for (final d in _done) _doneRow(d),
                    ],
                  ],
                ),
              ),
      ),
    );
  }

  Widget _step(String n, String title, String help) => Padding(
    padding: const EdgeInsets.only(top: 6, bottom: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 13,
          backgroundColor: _blue,
          child: Text(
            n,
            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800)),
              Text(help, style: const TextStyle(fontSize: 12.5, color: StockColors.muted, height: 1.3)),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _driverBox() => Container(
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: _driverId == null && !_hand ? const Color(0xFFBCD3EC) : StockColors.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String?>(
          initialValue: _hand ? '__hand__' : _driverId,
          isExpanded: true,
          decoration: stockInput('Chauffeur'),
          hint: const Text('Choisir le chauffeur'),
          items: [
            for (final x in _drivers) DropdownMenuItem<String?>(value: x.id, child: Text('🚚 ${x.name}')),
            const DropdownMenuItem<String?>(value: '__hand__', child: Text('— Remis en main propre —')),
          ],
          onChanged: (v) => setState(() {
            _hand = v == '__hand__';
            _driverId = _hand ? null : v;
          }),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            style: TextButton.styleFrom(foregroundColor: StockColors.teal),
            onPressed: _newDriver,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Nouveau chauffeur'),
          ),
        ),
      ],
    ),
  );

  Widget _shipBar(List<StockDelivery> todo) {
    final problems = todo.where((d) => _problemOf(d) != null).length;
    final noDriver = _driverId == null && !_hand;
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        boxShadow: [BoxShadow(color: Color(0x1A000000), blurRadius: 10, offset: Offset(0, -2))],
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                problems > 0
                    ? '$problems produit${problems > 1 ? 's' : ''} sans lot valable'
                    : noDriver
                    ? 'Choisissez le chauffeur (étape 1)'
                    : '✓ Tout est prêt : ${todo.length} produit${todo.length > 1 ? 's' : ''}',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: problems > 0 || noDriver ? _red : StockColors.ok,
                ),
              ),
              const SizedBox(height: 6),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: _blue,
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _shipAll,
                icon: const Icon(Icons.local_shipping_rounded),
                label: Text(
                  'Expédier toute la demande (${todo.length} produit${todo.length > 1 ? 's' : ''})',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Avancement : combien de produits de la demande sont partis.
  Widget _progress(List<StockDelivery> todo) {
    final total = todo.length + _done.length;
    final done = _done.length;
    final farms = {
      for (final d in [...todo, ..._done]) d.farmName,
    }.toList()..sort();
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: StockColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '$done / $total',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          color: done == total ? StockColors.ok : _blue,
                        ),
                      ),
                      TextSpan(
                        text: '  produit${total > 1 ? 's' : ''} expédié${done > 1 ? 's' : ''}',
                        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: StockColors.ink),
                      ),
                    ],
                  ),
                ),
              ),
              if (todo.isNotEmpty)
                StockTag('${todo.length} À EXPÉDIER', background: const Color(0xFFEAF2FB), foreground: _blue)
              else
                const StockTag('TERMINÉ', background: StockColors.okTint, foreground: StockColors.ok),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: total == 0 ? 0 : done / total,
              minHeight: 8,
              backgroundColor: const Color(0xFFEAF2FB),
              color: done == total ? StockColors.ok : _blue,
            ),
          ),
          if (farms.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text('🏠 Pour : ${farms.join(', ')}', style: const TextStyle(fontSize: 12.5, color: StockColors.muted)),
          ],
        ],
      ),
    );
  }

  Widget _allDone() => Container(
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(color: StockColors.okTint, borderRadius: BorderRadius.circular(14)),
    child: const Column(
      children: [
        Icon(Icons.check_circle_rounded, size: 44, color: StockColors.ok),
        SizedBox(height: 6),
        Text(
          'Toute la demande est expédiée.',
          textAlign: TextAlign.center,
          style: TextStyle(fontWeight: FontWeight.w800, color: StockColors.ok),
        ),
      ],
    ),
  );

  Widget _section(String title, int count, Color color) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      '$title ($count)',
      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: .6, color: color),
    ),
  );

  Widget _farmHeader(String farm, int count) => Padding(
    padding: const EdgeInsets.only(top: 4, bottom: 8),
    child: Row(
      children: [
        const Icon(Icons.home_work_outlined, size: 18, color: StockColors.ink),
        const SizedBox(width: 6),
        Expanded(
          child: Text(farm, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
        ),
        Text('$count produit${count > 1 ? 's' : ''}', style: const TextStyle(fontSize: 12, color: StockColors.muted)),
      ],
    ),
  );

  Widget _todoCard(StockDelivery d, int n) {
    final lot = _choice[d.id];
    final problem = widget.canShip ? _problemOf(d) : null;
    final exp = lot?.expiryDate == null ? null : DateTime.tryParse(lot!.expiryDate!);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: problem != null ? const Color(0xFFF0C4C4) : const Color(0xFFBCD3EC)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 11,
                backgroundColor: const Color(0xFFEAF2FB),
                child: Text(
                  '$n',
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: _blue),
                ),
              ),
              const SizedBox(width: 8),
              StockPhoto(fileId: d.photoFileId, fallback: d.categoryIcon, size: 46),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(d.itemName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
                    if (d.note != null && d.note!.isNotEmpty)
                      Text(
                        '« ${d.note} »',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: StockColors.muted),
                      ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    stockQty(d.requestedQuantity),
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900, color: _blue),
                  ),
                  Text(d.unit, style: const TextStyle(fontSize: 11.5, color: StockColors.muted)),
                ],
              ),
            ],
          ),
          if (widget.canShip) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
              decoration: BoxDecoration(
                color: problem != null ? const Color(0xFFFBE9E9) : const Color(0xFFF4F8FC),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Icon(
                    problem != null ? Icons.error_outline_rounded : Icons.inventory_2_outlined,
                    size: 18,
                    color: problem != null ? _red : _blue,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      problem ??
                          [
                            lot!.lotNumber == 'SANS-LOT' ? 'Sans n° de lot' : 'Lot ${lot.lotNumber}',
                            '${lot.locationType == 'frigo' ? '❄ ' : ''}${lot.locationName}',
                            if (exp != null) 'périme ${DateFormat('dd/MM/yy').format(exp)}',
                          ].join(' · '),
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: problem != null ? _red : StockColors.ink,
                      ),
                    ),
                  ),
                  TextButton(
                    style: TextButton.styleFrom(foregroundColor: _blue, visualDensity: VisualDensity.compact),
                    onPressed: (_lots[d.itemId] ?? []).isEmpty ? null : () => _changeLot(d),
                    child: Text(lot == null ? 'Choisir' : 'Changer'),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _doneRow(StockDelivery d) {
    final received = !d.inTransit;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () async {
            final changed = await widget.open(d);
            if (changed == true) _changed = true;
            if (mounted) _load();
          },
          child: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: StockColors.border),
            ),
            child: Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: StockColors.ok, size: 20),
                const SizedBox(width: 8),
                StockPhoto(fileId: d.photoFileId, fallback: d.categoryIcon, size: 34),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${d.itemName} → ${d.farmName}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                      ),
                      Text(
                        [
                          if (d.lotNumber.isNotEmpty && d.lotNumber != 'SANS-LOT') 'lot ${d.lotNumber}',
                          if (d.driverName != null) '🚚 ${d.driverName}',
                        ].join(' · '),
                        style: const TextStyle(fontSize: 11.5, color: StockColors.muted),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      '${stockQty(d.quantity)} ${d.unit}',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                    const SizedBox(height: 2),
                    received
                        ? const StockTag('REÇU', background: StockColors.okTint, foreground: StockColors.ok)
                        : const StockTag('EN ROUTE', background: StockColors.warnTint, foreground: StockColors.warn),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
