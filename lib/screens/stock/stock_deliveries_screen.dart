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
