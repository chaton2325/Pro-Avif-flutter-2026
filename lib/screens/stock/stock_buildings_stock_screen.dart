import 'package:flutter/material.dart';
import '../../models/stock.dart';
import '../../services/permission_service.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/stock_exit_sheet.dart';
import '../../widgets/stock_use_sheet.dart';
import '../../widgets/stock_widgets.dart';
import 'stock_exits_history_screen.dart';
import 'stock_usage_history_screen.dart';

/// « Stock des bâtiments » : combien de chaque matériel il y a dans chaque bâtiment, vu par
/// bâtiment (ce qu'il a sur place) ou par matériel (où il se trouve, et le total). Lecture
/// Tout le matériel livré y figure (consommables compris) ; avec stock.utiliser, un bouton
/// « Utiliser » déclare ce qui a été utilisé. Un compte rattaché à des bâtiments ne voit que les
/// siens (filtre du service).
class StockBuildingsStockScreen extends StatefulWidget {
  const StockBuildingsStockScreen({super.key});

  @override
  State<StockBuildingsStockScreen> createState() => _StockBuildingsStockScreenState();
}

/// Un matériel dans un bâtiment, tous lots additionnés.
class _Row {
  final StockSiteItem first;
  double quantity = 0; // total dans le bâtiment (en stock + en utilisation)
  double inUse = 0;
  final List<StockSiteItem> lots = [];

  _Row(this.first);

  void add(StockSiteItem s) {
    quantity += s.total;
    inUse += s.inUse;
    lots.add(s);
  }

  /// « Lot A : 3 · Lot B : 2 » s'il y a des lots, sinon null.
  String? get lotsText {
    final real = lots.where((l) => !l.noLot).toList();
    if (real.isEmpty) return null;
    return real.map((l) => 'Lot ${l.lotNumber} : ${stockQty(l.total)}').join(' · ');
  }
}

/// Un groupe (un bâtiment, ou un matériel) et ses lignes.
class _Group {
  final String id;
  final String title;
  final String? photoFileId;
  final String icon;
  final String unit;
  final List<_Row> rows;

  _Group(this.id, this.title, this.rows, {this.photoFileId, this.icon = '🏠', this.unit = ''});

  double get total => rows.fold(0, (a, r) => a + r.quantity);
}

class _StockBuildingsStockScreenState extends State<StockBuildingsStockScreen> {
  final _api = StockService.instance;
  final _search = TextEditingController();
  List<StockSiteItem>? _items;
  String? _error;
  bool _byItem = false; // false : par bâtiment ; true : par matériel

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _history() => Navigator.push(context, MaterialPageRoute(builder: (_) => const StockUsageHistoryScreen()));

  Future<void> _load() async {
    try {
      final items = await _api.allSiteItems();
      if (mounted) setState(() => (_items = items, _error = null));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  /// Regroupe par bâtiment (lignes = matériels) ou par matériel (lignes = bâtiments), en
  /// gardant ce qui correspond à la recherche (nom du bâtiment ou du matériel).
  List<_Group> _groups() {
    final q = _search.text.trim().toLowerCase();
    final items = _items!
        .where((s) => q.isEmpty || s.farmName.toLowerCase().contains(q) || s.itemName.toLowerCase().contains(q))
        .toList();
    final groups = <String, Map<String, _Row>>{};
    final heads = <String, StockSiteItem>{};
    for (final s in items) {
      final g = _byItem ? s.itemId : s.farmId;
      final r = _byItem ? s.farmId : s.itemId;
      heads.putIfAbsent(g, () => s);
      groups.putIfAbsent(g, () => {}).putIfAbsent(r, () => _Row(s)).add(s);
    }
    int byName(_Row a, _Row b) => _byItem
        ? a.first.farmName.toLowerCase().compareTo(b.first.farmName.toLowerCase())
        : a.first.itemName.toLowerCase().compareTo(b.first.itemName.toLowerCase());
    final out = [
      for (final e in groups.entries)
        _byItem
            ? _Group(
                e.key,
                heads[e.key]!.itemName,
                e.value.values.toList()..sort(byName),
                photoFileId: heads[e.key]!.photoFileId,
                icon: heads[e.key]!.categoryIcon,
                unit: heads[e.key]!.unit,
              )
            : _Group(e.key, heads[e.key]!.farmName, e.value.values.toList()..sort(byName)),
    ];
    return out..sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: StockColors.surface,
      appBar: AppBar(
        backgroundColor: StockColors.tealDark,
        foregroundColor: Colors.white,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Stock des bâtiments', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            Text('Matériel présent dans chaque bâtiment', style: TextStyle(fontSize: 12, color: Colors.white70)),
          ],
        ),
        actions: [
          if (PermissionService.instance.canSeeUsage)
            IconButton(
              tooltip: 'Déjà utilisé (historique)',
              icon: const Icon(Icons.history_rounded),
              onPressed: _history,
            ),
        ],
      ),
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
                      style: const TextStyle(color: Color(0xFF9B1C1C)),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(onPressed: _load, child: const Text('Réessayer')),
                  ],
                ),
              ),
            )
          : _items == null
          ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
          : RefreshIndicator(color: StockColors.teal, onRefresh: _load, child: _list()),
    );
  }

  Widget _list() {
    final groups = _groups();
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
      children: [
        if (PermissionService.instance.canSeeUsage) ...[
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: StockColors.tealDark,
              side: const BorderSide(color: StockColors.teal),
              minimumSize: const Size.fromHeight(44),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: _history,
            icon: const Icon(Icons.history_rounded),
            label: const Text('Historique de ce qui est déjà utilisé', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
          const SizedBox(height: 8),
        ],
        // Chacun voit les sorties de ses bâtiments (tous avec stock.sorties).
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: const Color(0xFF9B1C1C),
            side: const BorderSide(color: Color(0xFFE3B4B4)),
            minimumSize: const Size.fromHeight(44),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const StockExitsHistoryScreen())),
          icon: const Icon(Icons.logout_rounded),
          label: const Text('Historique des sorties', style: TextStyle(fontWeight: FontWeight.w800)),
        ),
        const SizedBox(height: 12),
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, icon: Icon(Icons.home_work_outlined), label: Text('Par bâtiment')),
            ButtonSegment(value: true, icon: Icon(Icons.inventory_2_outlined), label: Text('Par matériel')),
          ],
          selected: {_byItem},
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
            selectedBackgroundColor: StockColors.tealTint,
            selectedForegroundColor: StockColors.tealDark,
          ),
          onSelectionChanged: (v) => setState(() => _byItem = v.first),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _search,
          onChanged: (_) => setState(() {}),
          decoration: stockInput('Rechercher un bâtiment ou un matériel').copyWith(
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _search.text.isEmpty
                ? null
                : IconButton(icon: const Icon(Icons.close_rounded), onPressed: () => setState(() => _search.clear())),
          ),
        ),
        const SizedBox(height: 6),
        if (groups.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 40, 16, 0),
            child: Text(
              _items!.isEmpty
                  ? 'Aucun matériel dans les bâtiments pour le moment.'
                  : 'Rien ne correspond à « ${_search.text.trim()} ».',
              textAlign: TextAlign.center,
              style: const TextStyle(color: StockColors.muted, height: 1.4),
            ),
          )
        else
          for (final g in groups) _groupCard(g),
      ],
    );
  }

  Widget _groupCard(_Group g) => Container(
    margin: const EdgeInsets.only(top: 10),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: StockColors.border),
    ),
    child: Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        key: PageStorageKey('${_byItem ? 'i' : 'f'}-${g.id}'),
        initiallyExpanded: true,
        tilePadding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
        childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        leading: _byItem
            ? StockPhoto(fileId: g.photoFileId, fallback: g.icon, size: 40)
            : Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: StockColors.tealTint, borderRadius: BorderRadius.circular(12)),
                child: const Icon(Icons.home_work_rounded, color: StockColors.teal),
              ),
        title: Text(g.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
        subtitle: Text(
          _byItem
              ? 'Total : ${stockQty(g.total)} ${g.unit} · ${g.rows.length} bâtiment${g.rows.length > 1 ? 's' : ''}'
              : '${g.rows.length} matériel${g.rows.length > 1 ? 's' : ''}',
          style: const TextStyle(fontSize: 12, color: StockColors.muted),
        ),
        children: [for (final r in g.rows) _row(r)],
      ),
    ),
  );

  Widget _row(_Row r) {
    final s = r.first;
    final lots = r.lotsText;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: StockColors.border)),
      ),
      child: Row(
        children: [
          if (_byItem)
            const Padding(
              padding: EdgeInsets.only(right: 10),
              child: Icon(Icons.home_work_outlined, color: StockColors.muted, size: 20),
            )
          else
            Padding(
              padding: const EdgeInsets.only(right: 10),
              child: StockPhoto(fileId: s.photoFileId, fallback: s.categoryIcon, size: 32),
            ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _byItem ? s.farmName : s.itemName,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
                ),
                if (lots != null) Text(lots, style: const TextStyle(fontSize: 11.5, color: StockColors.muted)),
                if (r.inUse > 0) stockInUseText(r.quantity - r.inUse, r.inUse, s.unit),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            '${stockQty(r.quantity)} ${s.unit}',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: StockColors.tealDark),
          ),
          if (stockCanUse() && r.lots.any((l) => l.usable)) ...[
            const SizedBox(width: 8),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: StockColors.tealDark,
                side: const BorderSide(color: StockColors.teal),
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              onPressed: () async {
                if (await showStockUseForLots(context, r.lots) && mounted) _load();
              },
              child: const Text('Utiliser', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
          if (stockCanExit() && r.lots.any((l) => l.total > 0)) ...[
            const SizedBox(width: 4),
            IconButton(
              tooltip: 'Sortir du stock (cassé, périmé…)',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.logout_rounded, color: Color(0xFF9B1C1C)),
              onPressed: () async {
                if (await showStockExitForLots(context, r.lots) && mounted) _load();
              },
            ),
          ],
        ],
      ),
    );
  }
}
