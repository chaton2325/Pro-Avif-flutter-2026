import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/stock.dart';
import '../../services/permission_service.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/stock_location_contents.dart';
import '../../widgets/stock_widgets.dart';
import 'stock_delivery_detail_screen.dart';
import 'stock_item_sheet_screen.dart';
import 'stock_transfer_screens.dart';

/// Suivi & alertes (M8) : ALERTES (maquette écran 15 — un appui ouvre ce qu'elles visent) et
/// UTILISATION PAR LOT (écran 13 — reçu / utilisé / restant, bâtiments livrés ; un appui ouvre
/// le parcours du lot, écran 14).
class StockTrackingScreen extends StatefulWidget {
  final bool isAdmin;

  const StockTrackingScreen({super.key, this.isAdmin = false});

  @override
  State<StockTrackingScreen> createState() => _StockTrackingScreenState();
}

class _StockTrackingScreenState extends State<StockTrackingScreen> with SingleTickerProviderStateMixin {
  static const _page = 50;
  final _api = StockService.instance;
  late final TabController _tabs = TabController(length: 2, vsync: this);
  // Alertes
  List<StockAlert>? _alerts;
  String? _alertType;
  // Utilisation par lot
  List<StockCategory> _cats = [];
  List<StockItem> _items = [];
  String? _catId;
  String? _itemId;
  String _state = 'in_stock';
  List<StockLotUsage>? _lots;
  Map<String, int> _lotCounts = {};
  int _lotTotal = 0;
  bool _loadingMore = false;
  String? _error;

  bool get _canMove => widget.isAdmin || PermissionService.instance.can('stock.deplacer');
  bool get _canReceive => widget.isAdmin || PermissionService.instance.can('stock.recevoir');
  bool get _canDeliver => widget.isAdmin || PermissionService.instance.can('stock.livrer');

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

  Future<void> _loadAll() async {
    try {
      final r = await Future.wait([_api.alerts(), _api.categories(), _api.items()]);
      if (!mounted) return;
      final (_, alerts) = r[0] as (Map<String, int>, List<StockAlert>);
      setState(() {
        _alerts = alerts;
        _cats = r[1] as List<StockCategory>;
        _items = r[2] as List<StockItem>;
        _error = null;
      });
      await _loadLots();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _loadAlerts() async {
    try {
      final (_, alerts) = await _api.alerts();
      if (mounted) setState(() => _alerts = alerts);
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  Future<void> _loadLots() async {
    try {
      final (total, counts, lots) = await _api.lotsUsage(
        categoryId: _catId,
        itemId: _itemId,
        state: _state,
        limit: _page,
      );
      if (!mounted) return;
      setState(() {
        _lots = lots;
        _lotCounts = counts;
        _lotTotal = total;
      });
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  Future<void> _moreLots() async {
    if (_loadingMore) return; // pas de double chargement
    setState(() => _loadingMore = true);
    try {
      final (total, counts, lots) = await _api.lotsUsage(
        categoryId: _catId,
        itemId: _itemId,
        state: _state,
        skip: _lots!.length,
        limit: _page,
      );
      if (mounted) {
        setState(() {
          _lots!.addAll(lots);
          _lotCounts = counts;
          _lotTotal = total;
        });
      }
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _openAlert(StockAlert a) async {
    final Widget? screen = switch (a.targetKind) {
      'item' => StockItemSheetScreen(itemId: a.targetId, canMove: _canMove, canExport: true),
      'delivery' => StockDeliveryDetailScreen(deliveryId: a.targetId, canReceive: _canReceive, canReturn: _canDeliver),
      'transfer' => StockTransferDetailScreen(transferId: a.targetId, canReceive: _canReceive || _canDeliver),
      'location' => Scaffold(
        backgroundColor: StockColors.surface,
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          foregroundColor: StockColors.ink,
          title: Text(a.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
        ),
        body: StockLocationContents(locationId: a.targetId, canMove: _canMove),
      ),
      _ => null,
    };
    if (screen == null) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    if (mounted) _loadAlerts(); // l'alerte a peut-être été traitée
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: StockColors.surface,
    appBar: AppBar(
      backgroundColor: StockColors.tealDark,
      foregroundColor: Colors.white,
      title: const Text('Suivi & alertes', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
      bottom: TabBar(
        controller: _tabs,
        indicatorColor: Colors.white,
        labelColor: Colors.white,
        unselectedLabelColor: Colors.white60,
        labelStyle: const TextStyle(fontWeight: FontWeight.w700),
        tabs: [
          Tab(text: _alerts == null ? 'Alertes' : 'Alertes (${_alerts!.length})'),
          const Tab(text: 'Utilisation par lot'),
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
                OutlinedButton(onPressed: _loadAll, child: const Text('Réessayer')),
              ],
            ),
          )
        : _alerts == null
        ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
        : TabBarView(controller: _tabs, children: [_alertsTab(), _lotsTab()]),
  );

  // --- Alertes -----------------------------------------------------------------------------
  static const _typeLabels = {
    'to_check': '🌡 À vérifier',
    'expired': '⛔ Périmés',
    'low': '📉 Sous le seuil',
    'expiry': '⏳ Péremption',
    'gap': '⚠ Écarts',
    'late': '🚚 En route',
    'unused': '💤 Inutilisés',
  };

  Widget _chip(String label, bool on, VoidCallback tap) => Padding(
    padding: const EdgeInsets.only(right: 6),
    child: ChoiceChip(
      label: Text(label, style: TextStyle(fontSize: 12.5, color: on ? Colors.white : StockColors.ink)),
      selected: on,
      showCheckmark: false,
      selectedColor: StockColors.teal,
      backgroundColor: Colors.white,
      onSelected: (_) => tap(),
    ),
  );

  Widget _alertsTab() {
    final all = _alerts!;
    final types = {for (final a in all) a.type};
    final shown = all.where((a) => _alertType == null || a.type == _alertType).toList();
    return Column(
      children: [
        if (types.length > 1)
          Container(
            color: Colors.white,
            height: 50,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _chip('Toutes', _alertType == null, () => setState(() => _alertType = null)),
                for (final t in _typeLabels.keys.where(types.contains))
                  _chip(
                    '${_typeLabels[t]} (${all.where((a) => a.type == t).length})',
                    _alertType == t,
                    () => setState(() => _alertType = t),
                  ),
              ],
            ),
          ),
        Expanded(
          child: RefreshIndicator(
            color: StockColors.teal,
            onRefresh: _loadAlerts,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                if (shown.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 60),
                    child: Text(
                      '✓ Aucune alerte.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: StockColors.ok, fontWeight: FontWeight.w700),
                    ),
                  ),
                for (final a in shown) _alertCard(a),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _alertCard(StockAlert a) {
    final (bg, border) = switch (a.severity) {
      3 => (const Color(0xFFFBE9E9), const Color(0xFFF0C4C4)),
      2 => (StockColors.warnTint, const Color(0xFFF1D28F)),
      _ => (Colors.white, StockColors.border),
    };
    final when = a.at == null ? null : _when(a.at!);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _openAlert(a),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: border),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(a.icon, style: const TextStyle(fontSize: 20)),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(a.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
                      const SizedBox(height: 2),
                      Text(a.detail, style: const TextStyle(fontSize: 12.5, color: StockColors.ink, height: 1.3)),
                    ],
                  ),
                ),
                if (when != null) ...[
                  const SizedBox(width: 8),
                  Text(when, style: const TextStyle(fontSize: 11.5, color: StockColors.muted)),
                ],
                const Icon(Icons.chevron_right_rounded, color: StockColors.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _when(DateTime at) {
    final d = DateUtils.dateOnly(at.toLocal());
    final today = DateUtils.dateOnly(DateTime.now());
    final diff = today.difference(d).inDays;
    if (diff == 0) return 'aujourd\'hui';
    if (diff == 1) return 'hier';
    return DateFormat('dd/MM').format(d);
  }

  // --- Utilisation par lot -----------------------------------------------------------------
  Widget _lotsTab() {
    final lots = _lots;
    final items = _items.where((i) => _catId == null || i.categoryId == _catId).toList();
    return Column(
      children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      initialValue: _catId,
                      isExpanded: true,
                      decoration: stockInput('Catégorie').copyWith(isDense: true),
                      items: [
                        const DropdownMenuItem<String?>(value: null, child: Text('Toutes')),
                        for (final c in _cats)
                          DropdownMenuItem<String?>(value: c.id, child: Text('${c.icon} ${c.name}')),
                      ],
                      onChanged: (v) {
                        setState(() {
                          _catId = v;
                          _itemId = null;
                          _lots = null;
                        });
                        _loadLots();
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<String?>(
                      key: ValueKey(_catId), // remis à zéro quand la catégorie change
                      initialValue: _itemId,
                      isExpanded: true,
                      decoration: stockInput('Article').copyWith(isDense: true),
                      items: [
                        const DropdownMenuItem<String?>(value: null, child: Text('Tous')),
                        for (final i in items)
                          DropdownMenuItem<String?>(
                            value: i.id,
                            child: Text(i.name, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: (v) {
                        setState(() {
                          _itemId = v;
                          _lots = null;
                        });
                        _loadLots();
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 36,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    for (final (s, label) in [('in_stock', 'En stock'), ('empty', 'Épuisés'), ('expired', 'Périmés')])
                      _chip('$label${_lotCounts[s] == null ? '' : ' (${_lotCounts[s]})'}', _state == s, () {
                        setState(() {
                          _state = s;
                          _lots = null;
                        });
                        _loadLots();
                      }),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: lots == null
              ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
              : RefreshIndicator(
                  color: StockColors.teal,
                  onRefresh: _loadLots,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                    children: [
                      if (lots.isEmpty)
                        const Padding(
                          padding: EdgeInsets.only(top: 60),
                          child: Text(
                            'Aucun lot.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: StockColors.muted),
                          ),
                        ),
                      for (final l in lots) _lotCard(l),
                      if (lots.length < _lotTotal)
                        Center(
                          child: OutlinedButton.icon(
                            onPressed: _loadingMore ? null : _moreLots,
                            icon: _loadingMore
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(strokeWidth: 2, color: StockColors.teal),
                                  )
                                : const Icon(Icons.expand_more_rounded),
                            label: Text('Voir plus (${_lotTotal - lots.length})'),
                          ),
                        ),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget _lotCard(StockLotUsage l) {
    final ratio = l.received <= 0 ? 0.0 : (l.used / l.received).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => StockLotDetailScreen(itemId: l.itemId, lotNumber: l.lotNumber),
            ),
          ),
          child: Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: StockColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${l.lotNumber == 'SANS-LOT' ? 'Sans n° de lot' : l.lotNumber} · ${l.itemName}',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ),
                    Text(
                      '${stockQty(l.used)}/${stockQty(l.received)}',
                      style: const TextStyle(fontWeight: FontWeight.w800, color: StockColors.tealDark),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: ratio,
                    minHeight: 6,
                    backgroundColor: const Color(0xFFE8ECEA),
                    color: StockColors.teal,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  [
                    '${stockQty(l.remaining)} restant${l.remaining > 1 ? 's' : ''}',
                    l.farms.isEmpty ? 'pas encore utilisé' : 'livré à ${l.farms.join(', ')}',
                    if (l.expiryDate != null) 'exp. ${_month(l.expiryDate!)}',
                  ].join(' · '),
                  style: const TextStyle(fontSize: 12, color: StockColors.muted),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

String _month(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? iso : DateFormat('MM/yyyy').format(d);
}

/// Un lot (maquette écran 14) : reçu / utilisé / restant, utilisation par bâtiment (utile en cas
/// de rappel de lot) et parcours complet (entrée, livraisons, déplacements, retours).
class StockLotDetailScreen extends StatefulWidget {
  final String itemId;
  final String lotNumber;

  const StockLotDetailScreen({super.key, required this.itemId, required this.lotNumber});

  @override
  State<StockLotDetailScreen> createState() => _StockLotDetailScreenState();
}

class _StockLotDetailScreenState extends State<StockLotDetailScreen> {
  StockLotUsage? _l;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final l = await StockService.instance.lotDetail(widget.itemId, widget.lotNumber);
      if (mounted) setState(() => _l = l);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = _l;
    return Scaffold(
      backgroundColor: StockColors.surface,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        foregroundColor: StockColors.ink,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              widget.lotNumber == 'SANS-LOT' ? 'Sans n° de lot' : 'Lot ${widget.lotNumber}',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
            ),
            if (l != null)
              Text(
                '${l.itemName}${l.expiryDate == null ? '' : ' · exp. ${_month(l.expiryDate!)}'}',
                style: const TextStyle(fontSize: 12, color: StockColors.muted),
              ),
          ],
        ),
      ),
      body: _error != null
          ? Center(
              child: Text(_error!, style: const TextStyle(color: Color(0xFF9B1C1C))),
            )
          : l == null
          ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
              children: [
                Row(
                  children: [
                    _stat(stockQty(l.received), 'Reçu', StockColors.tealDark),
                    const SizedBox(width: 8),
                    _stat(stockQty(l.used), 'Utilisé', StockColors.warn),
                    const SizedBox(width: 8),
                    _stat(stockQty(l.remaining), 'Restant', StockColors.ok),
                  ],
                ),
                const SizedBox(height: 16),
                _title('Utilisation par bâtiment'),
                if (l.perFarm.isEmpty) const Text('Pas encore livré.', style: TextStyle(color: StockColors.muted)),
                for (final (farm, q) in l.perFarm)
                  Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: StockColors.border),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text('🏠 $farm', style: const TextStyle(fontWeight: FontWeight.w700)),
                        ),
                        Text('${stockQty(q)} ${l.unit}', style: const TextStyle(fontWeight: FontWeight.w800)),
                      ],
                    ),
                  ),
                const SizedBox(height: 16),
                _title('Parcours du lot'),
                for (final s in l.path) _step(l, s),
              ],
            ),
    );
  }

  Widget _title(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      t.toUpperCase(),
      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: .6, color: StockColors.muted),
    ),
  );

  Widget _stat(String v, String label, Color c) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: StockColors.border),
      ),
      child: Column(
        children: [
          Text(
            v,
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: c),
          ),
          Text(label, style: const TextStyle(fontSize: 12, color: StockColors.muted)),
        ],
      ),
    ),
  );

  Widget _step(StockLotUsage l, StockLotStep s) {
    final (label, color) = switch (s.type) {
      'entree' => ('Entrée ${stockQty(s.quantity)} ${l.unit} dans ${s.toLocationName ?? '?'}', StockColors.ok),
      'sortie' => ('Livraison ${stockQty(s.quantity)} ${l.unit} → ${s.farmName ?? '?'}', StockColors.warn),
      'deplacement' => (
        'Déplacement ${stockQty(s.quantity)} ${l.unit} ${s.fromLocationName ?? '?'} → ${s.toLocationName ?? '?'}',
        StockColors.tealDark,
      ),
      'retour' => ('Retour ${stockQty(s.quantity)} ${l.unit} dans ${s.toLocationName ?? '?'}', StockColors.ok),
      _ => ('Correction ${stockQty(s.quantity)} ${l.unit}', StockColors.muted),
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Column(
          children: [
            Container(
              width: 12,
              height: 12,
              margin: const EdgeInsets.only(top: 4),
              decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            ),
            Container(width: 2, height: 40, color: StockColors.border),
          ],
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(
                [
                  if (s.at != null) DateFormat('dd/MM/yyyy HH:mm').format(s.at!),
                  if (s.by != null) 'par ${s.by}',
                  if (s.type == 'sortie' && s.fromLocationName != null) 'depuis ${s.fromLocationName}',
                  if (s.note != null && s.type != 'sortie') s.note!,
                ].join(' · '),
                style: const TextStyle(fontSize: 12, color: StockColors.muted),
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ],
    );
  }
}
