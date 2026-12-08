import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/stock.dart';
import '../../services/permission_service.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/stock_widgets.dart';
import 'stock_delivery_detail_screen.dart';
import 'stock_delivery_form_screen.dart';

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
  bool get _canPrevalidate => widget.isAdmin || PermissionService.instance.can('stock.prevalider');
  bool get _canRequest => _canDeliver || PermissionService.instance.can('stock.demander');

  /// Compte rattaché à des bâtiments : la liste ne montre que les leurs (filtre du service).
  bool get _mine => widget.farmId != null || (!widget.isAdmin && PermissionService.instance.attachedFarmIds != null);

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

  /// Regroupe par liste des besoins (dans l'ordre d'apparition) ; une demande isolée reste seule.
  List<({String? needNumber, List<StockDelivery> items})> _groupByNeed(List<StockDelivery> items) {
    final out = <({String? needNumber, List<StockDelivery> items})>[];
    final index = <String, int>{};
    for (final d in items) {
      final n = d.needNumber;
      if (n == null) {
        out.add((needNumber: null, items: [d]));
      } else if (index.containsKey(n)) {
        out[index[n]!].items.add(d);
      } else {
        index[n] = out.length;
        out.add((needNumber: n, items: [d]));
      }
    }
    return out;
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
                'Touchez une demande pour la prévalider (telle quelle) ou la refuser avec un motif.',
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
          // À expédier : les demandes venues d'une même liste des besoins forment une seule carte.
          if (key == 'pending')
            for (final g in _groupByNeed(items))
              g.needNumber == null
                  ? stockDeliveryCard(g.items.first, onTap: () => _open(g.items.first))
                  : _needCard(g.needNumber!, g.items)
          else
            for (final d in items) stockDeliveryCard(d, onTap: () => _open(d)),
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
Widget stockDeliveryCard(StockDelivery d, {VoidCallback? onTap}) {
  final (tag, bg, fg) = d.toPrevalidate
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
                    d.shipped ? '−${stockQty(d.quantity)} ${d.unit}' : '${stockQty(d.requestedQuantity)} ${d.unit}',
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

/// Une liste des besoins à expédier : avancement (expédiés / total), les produits encore à
/// expédier groupés par bâtiment avec un bouton « Expédier » chacun, puis ceux déjà partis.
/// Renvoie (pop) true si quelque chose a été expédié.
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
  List<StockDelivery>? _todo;
  List<StockDelivery> _done = [];
  String? _error;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final api = StockService.instance;
      final r = await Future.wait([
        api.deliveries(status: 'pending', farmId: widget.farmId, limit: 100),
        api.deliveries(status: 'in_transit,received', farmId: widget.farmId, limit: 100),
      ]);
      if (!mounted) return;
      bool mine(StockDelivery d) => d.needNumber == widget.needNumber;
      setState(() {
        _todo = r[0].$3.where(mine).toList()..sort((a, b) => a.farmName.compareTo(b.farmName));
        _done = r[1].$3.where(mine).toList();
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _open(StockDelivery d) async {
    final changed = await widget.open(d);
    if (changed == true) _changed = true;
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final todo = _todo;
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
              const Text('Expédition de la liste', style: TextStyle(fontSize: 12, color: Colors.white70)),
            ],
          ),
        ),
        body: _error != null
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, style: const TextStyle(color: Color(0xFF9B1C1C))),
                    const SizedBox(height: 12),
                    OutlinedButton(onPressed: _load, child: const Text('Réessayer')),
                  ],
                ),
              )
            : todo == null
            ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
            : RefreshIndicator(
                color: StockColors.teal,
                onRefresh: _load,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
                  children: [
                    _progress(todo),
                    if (todo.isNotEmpty && widget.canShip) _howTo(),
                    if (todo.isEmpty) _allDone(),
                    if (todo.isNotEmpty) ...[
                      _section('À EXPÉDIER', todo.length, _blue),
                      for (final farm in {for (final d in todo) d.farmName}) ...[
                        _farmHeader(farm, todo.where((d) => d.farmName == farm).length),
                        for (final d in todo.where((d) => d.farmName == farm)) _todoCard(d, todo.indexOf(d) + 1),
                      ],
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

  /// Avancement : combien de produits de la liste sont partis.
  Widget _progress(List<StockDelivery> todo) {
    final total = todo.length + _done.length;
    final done = _done.length;
    final farms = {
      for (final d in [...todo, ..._done]) d.farmName,
    }.toList()..sort();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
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
                StockTag(
                  '${todo.length} RESTANT${todo.length > 1 ? 'S' : ''}',
                  background: const Color(0xFFEAF2FB),
                  foreground: _blue,
                )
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

  Widget _howTo() {
    Widget step(String n, String text) => Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          CircleAvatar(
            radius: 10,
            backgroundColor: _blue,
            child: Text(
              n,
              style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text, style: const TextStyle(fontSize: 12.5, color: _blue, height: 1.3)),
          ),
        ],
      ),
    );
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
      decoration: BoxDecoration(color: const Color(0xFFEAF2FB), borderRadius: BorderRadius.circular(12)),
      child: Column(
        children: [
          step('1', 'Touchez « Expédier » sur un produit.'),
          step('2', 'Choisissez le lot d\'où il sort et le chauffeur.'),
          step('3', 'Validez : le stock diminue et le produit part en route.'),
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
          'Tout est expédié pour cette liste.',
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

  Widget _todoCard(StockDelivery d, int n) => Container(
    margin: const EdgeInsets.only(bottom: 10),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: const Color(0xFFBCD3EC)),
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
            StockPhoto(fileId: d.photoFileId, fallback: d.categoryIcon, size: 48),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(d.itemName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
                  Text(d.number, style: const TextStyle(fontSize: 12, color: StockColors.muted)),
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
        if (d.note != null && d.note!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6, left: 30),
            child: Text('« ${d.note} »', style: const TextStyle(fontSize: 12, color: StockColors.muted)),
          ),
        const SizedBox(height: 10),
        widget.canShip
            ? FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: _blue,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: () => _open(d),
                icon: const Icon(Icons.local_shipping_rounded, size: 20),
                label: Text(
                  'Expédier ${stockQty(d.requestedQuantity)} ${d.unit}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              )
            : OutlinedButton(
                style: OutlinedButton.styleFrom(foregroundColor: _blue),
                onPressed: () => _open(d),
                child: const Text('Voir le détail'),
              ),
      ],
    ),
  );

  Widget _doneRow(StockDelivery d) {
    final received = !d.inTransit;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _open(d),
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
