import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/stock.dart';
import '../../services/permission_service.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/blocking_loader.dart';
import '../../widgets/stock_exit_sheet.dart';
import '../../widgets/stock_use_sheet.dart';
import '../../widgets/stock_widgets.dart';
import 'stock_transfer_screens.dart';
import 'stock_inventories_screen.dart' show StockInventoryNewScreen;
import 'stock_usage_history_screen.dart';

/// Matériel dans les bâtiments (M5, maquette écran 23) : ce que chaque bâtiment a sur place
/// (matériel non consommable), les transferts EN ROUTE (vers un bâtiment ou retour au magasin)
/// et ceux REÇUS. stock.livrer : faire partir du matériel, inventaire de départ ;
/// stock.recevoir : confirmer l'arrivée dans un bâtiment.
class StockMaterialScreen extends StatefulWidget {
  final bool isAdmin;

  const StockMaterialScreen({super.key, this.isAdmin = false});

  @override
  State<StockMaterialScreen> createState() => _StockMaterialScreenState();
}

class _StockMaterialScreenState extends State<StockMaterialScreen> with SingleTickerProviderStateMixin {
  static const _page = 30;
  final _api = StockService.instance;
  late final TabController _tabs = TabController(length: 4, vsync: this);
  List<StockSite>? _sites;
  final Map<String, List<List<StockTransfer>>> _transfers = {}; // un élément = un envoi (ses produits)
  final Map<String, int> _totals = {};
  Map<String, int> _counts = {};
  final Set<String> _loadingMore = {};
  String? _error;

  static const _done = 'received,rejected'; // onglet « Terminés » : reçus et refusés

  bool get _canSend => widget.isAdmin || PermissionService.instance.can('stock.livrer');
  bool get _canReceive => widget.isAdmin || PermissionService.instance.can('stock.recevoir');

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([
        _api.sites(),
        _api.transferGroups(status: 'pending', limit: _page),
        _api.transferGroups(status: 'in_transit', limit: _page),
        _api.transferGroups(status: _done, limit: _page),
      ]);
      if (!mounted) return;
      setState(() {
        _sites = r[0] as List<StockSite>;
        for (final (i, s) in [(1, 'pending'), (2, 'in_transit'), (3, _done)]) {
          final (total, counts, items) = r[i] as (int, Map<String, int>, List<List<StockTransfer>>);
          _transfers[s] = items;
          _totals[s] = total;
          _counts = counts;
        }
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _more(String status) async {
    if (_loadingMore.contains(status)) return; // pas de double chargement
    setState(() => _loadingMore.add(status));
    try {
      final (total, counts, items) = await _api.transferGroups(
        status: status,
        skip: _transfers[status]!.length,
        limit: _page,
      );
      if (mounted) {
        setState(() {
          _transfers[status]!.addAll(items);
          _totals[status] = total;
          _counts = counts;
        });
      }
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    } finally {
      if (mounted) setState(() => _loadingMore.remove(status));
    }
  }

  Future<void> _newTransfer([String? fromFarmId]) async {
    final sent = await Navigator.push<List<StockTransfer>>(
      context,
      MaterialPageRoute(
        builder: (_) => StockTransferFormScreen(fromFarmId: fromFarmId, isAdmin: widget.isAdmin),
      ),
    );
    if (sent == null || sent.isEmpty || !mounted) return;
    stockSnack(
      context,
      sent.length == 1
          ? '${sent.first.number} ${sent.first.isPending ? 'à expédier' : 'en route'} vers ${sent.first.destination}'
          : '${sent.length} mouvements ${sent.first.isPending ? 'à expédier' : 'en route'} vers ${sent.first.destination}',
      ok: true,
    );
    _tabs.animateTo(sent.first.isPending ? 1 : 2);
    _load();
  }

  Future<void> _openSite(StockSite s) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            StockSiteScreen(farmId: s.farmId, farmName: s.farmName, canSend: _canSend, isAdmin: widget.isAdmin),
      ),
    );
    if (mounted) _load();
  }

  Future<void> _openTransfer(StockTransfer t) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => StockTransferDetailScreen(
          transferId: t.id,
          // Un bâtiment confirme avec stock.recevoir ; un retour au magasin est réceptionné avec
          // stock.recevoir_retour (vérifié dans l'écran du transfert).
          canReceive: _canReceive,
        ),
      ),
    );
    if (changed == true && mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    String tab(String label, String k) => _counts[k] == null ? label : '$label (${_counts[k]})';
    return Scaffold(
      backgroundColor: StockColors.surface,
      appBar: AppBar(
        backgroundColor: StockColors.tealDark,
        foregroundColor: Colors.white,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Envois des bâtiments', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            Text('Bâtiment → bâtiment ou → magasin', style: TextStyle(fontSize: 12, color: Colors.white70)),
          ],
        ),
        bottom: TabBar(
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          controller: _tabs,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          labelStyle: const TextStyle(fontWeight: FontWeight.w700),
          tabs: [
            const Tab(text: 'Bâtiments'),
            Tab(text: tab('À expédier', 'pending')),
            Tab(text: tab('En route', 'in_transit')),
            Tab(
              text: _counts['received'] == null
                  ? 'Terminés'
                  : 'Terminés (${(_counts['received'] ?? 0) + (_counts['rejected'] ?? 0)})',
            ),
          ],
        ),
      ),
      floatingActionButton: _canSend
          ? FloatingActionButton.extended(
              backgroundColor: StockColors.teal,
              foregroundColor: Colors.white,
              onPressed: () => _newTransfer(),
              icon: const Icon(Icons.swap_horiz_rounded),
              label: const Text('Mouvement de matériel'),
            )
          : null,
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
          : _sites == null
          ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
          : TabBarView(
              controller: _tabs,
              children: [_sitesTab(), _transfersTab('pending'), _transfersTab('in_transit'), _transfersTab(_done)],
            ),
    );
  }

  Widget _sitesTab() => RefreshIndicator(
    color: StockColors.teal,
    onRefresh: _load,
    child: ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 96),
      children: [
        const Padding(
          padding: EdgeInsets.only(bottom: 10),
          child: Text(
            "Tout le matériel livré est suivi dans les bâtiments. Un consommable y reste jusqu'à ce "
            "qu'on déclare son utilisation (« Utiliser » ou « Tout est utilisé »).",
            style: TextStyle(fontSize: 12.5, color: StockColors.muted, height: 1.35),
          ),
        ),
        for (final s in _sites!)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(14),
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => _openSite(s),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: StockColors.border),
                  ),
                  child: Row(
                    children: [
                      const Text('🏠', style: TextStyle(fontSize: 20)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(s.farmName, style: const TextStyle(fontWeight: FontWeight.w800)),
                      ),
                      Text(
                        s.itemsCount == 0
                            ? 'aucun matériel'
                            : '${s.itemsCount} article${s.itemsCount > 1 ? 's' : ''} · ${stockQty(s.units)} u.',
                        style: const TextStyle(fontSize: 12, color: StockColors.muted),
                      ),
                      const Icon(Icons.chevron_right_rounded, color: StockColors.muted),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );

  Widget _transfersTab(String status) {
    final items = _transfers[status] ?? [];
    return RefreshIndicator(
      color: StockColors.teal,
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 96),
        children: [
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 60),
              child: Text(
                switch (status) {
                  'pending' => 'Aucun envoi à expédier.',
                  'in_transit' => 'Aucun matériel en route.',
                  _ => 'Aucun envoi reçu ou refusé.',
                },
                textAlign: TextAlign.center,
                style: const TextStyle(color: StockColors.muted),
              ),
            ),
          for (final g in items) stockTransferGroupCard(g, onTap: () => _openTransfer(g.first)),
          if (items.length < (_totals[status] ?? 0))
            Center(
              child: OutlinedButton.icon(
                onPressed: _loadingMore.contains(status) ? null : () => _more(status),
                icon: _loadingMore.contains(status)
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: StockColors.teal),
                      )
                    : const Icon(Icons.expand_more_rounded),
                label: Text('Voir plus (${(_totals[status] ?? 0) - items.length})'),
              ),
            ),
        ],
      ),
    );
  }
}

/// Un bâtiment : son matériel sur place et son journal. stock.livrer : inventaire de départ
/// et « Faire partir du matériel » depuis ce bâtiment.
class StockSiteScreen extends StatefulWidget {
  final String farmId;
  final String farmName;
  final bool canSend;
  final bool isAdmin;

  const StockSiteScreen({
    super.key,
    required this.farmId,
    required this.farmName,
    this.canSend = false,
    this.isAdmin = false,
  });

  @override
  State<StockSiteScreen> createState() => _StockSiteScreenState();
}

class _StockSiteScreenState extends State<StockSiteScreen> {
  static const _page = 30;
  final _api = StockService.instance;
  List<StockSiteItem>? _items;
  final List<StockSiteEntry> _journal = [];
  int _journalTotal = 0;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([_api.siteItems(widget.farmId), _api.siteJournal(widget.farmId, limit: _page)]);
      if (!mounted) return;
      final (total, entries) = r[1] as (int, List<StockSiteEntry>);
      setState(() {
        _items = r[0] as List<StockSiteItem>;
        _journal
          ..clear()
          ..addAll(entries);
        _journalTotal = total;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _more() async {
    if (_loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final (total, entries) = await _api.siteJournal(widget.farmId, skip: _journal.length, limit: _page);
      if (mounted) {
        setState(() {
          _journal.addAll(entries);
          _journalTotal = total;
        });
      }
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _inventory([StockSiteItem? current]) async {
    final done = await showStockStartInventorySheet(
      context,
      farmId: widget.farmId,
      farmName: widget.farmName,
      current: current,
    );
    if (done && mounted) {
      stockSnack(context, 'Inventaire enregistré', ok: true);
      _load();
    }
  }

  Future<void> _send() async {
    final sent = await Navigator.push<List<StockTransfer>>(
      context,
      MaterialPageRoute(
        builder: (_) => StockTransferFormScreen(fromFarmId: widget.farmId, isAdmin: widget.isAdmin),
      ),
    );
    if (sent == null || sent.isEmpty || !mounted) return;
    stockSnack(
      context,
      sent.length == 1
          ? '${sent.first.number} en route vers ${sent.first.destination}'
          : '${sent.length} mouvements en route vers ${sent.first.destination}',
      ok: true,
    );
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Scaffold(
      backgroundColor: StockColors.surface,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        foregroundColor: StockColors.ink,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.farmName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            const Text('Matériel sur place', style: TextStyle(fontSize: 12, color: StockColors.muted)),
          ],
        ),
        actions: [
          if (PermissionService.instance.canSeeUsage)
            IconButton(
              tooltip: 'Déjà utilisé (historique)',
              icon: const Icon(Icons.history_rounded),
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => StockUsageHistoryScreen(farmId: widget.farmId, farmName: widget.farmName),
                ),
              ),
            ),
          if (widget.canSend)
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: Colors.white),
              icon: const Icon(Icons.fact_check_outlined),
              label: const Text('Inventaire de départ', style: TextStyle(fontWeight: FontWeight.w800)),
              onPressed: () async {
                final done = await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(builder: (_) => StockInventoryNewScreen(direct: true, farmId: widget.farmId)),
                );
                if (done == true && mounted) _load();
              },
            ),
        ],
      ),
      floatingActionButton: widget.canSend && (items ?? []).isNotEmpty
          ? FloatingActionButton.extended(
              backgroundColor: StockColors.teal,
              foregroundColor: Colors.white,
              onPressed: _send,
              icon: const Icon(Icons.swap_horiz_rounded),
              label: const Text('Faire partir'),
            )
          : null,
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
          : items == null
          ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
          : RefreshIndicator(
              color: StockColors.teal,
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 96),
                children: [
                  if (items.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 20),
                      child: Text(
                        widget.canSend
                            ? 'Aucun matériel enregistré ici.\nTouchez l\'icône d\'inventaire en haut pour saisir '
                                  'le matériel déjà présent.'
                            : 'Aucun matériel enregistré ici.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: StockColors.muted, height: 1.4),
                      ),
                    ),
                  for (final i in items) _itemRow(i),
                  const SizedBox(height: 16),
                  Text(
                    'JOURNAL ($_journalTotal)',
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      letterSpacing: .6,
                      color: StockColors.muted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final e in _journal) _entryRow(e),
                  if (_journal.length < _journalTotal)
                    Center(
                      child: OutlinedButton.icon(
                        onPressed: _loadingMore ? null : _more,
                        icon: _loadingMore
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2, color: StockColors.teal),
                              )
                            : const Icon(Icons.expand_more_rounded),
                        label: Text('Voir plus (${_journalTotal - _journal.length})'),
                      ),
                    ),
                ],
              ),
            ),
    );
  }

  Widget _itemRow(StockSiteItem i) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: widget.canSend ? () => _inventory(i) : null,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: StockColors.border),
          ),
          child: Row(
            children: [
              StockPhoto(fileId: i.photoFileId, fallback: i.categoryIcon, size: 44),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(i.itemName, style: const TextStyle(fontWeight: FontWeight.w800)),
                    if (!i.noLot)
                      Text('Lot ${i.lotNumber}', style: const TextStyle(fontSize: 12, color: StockColors.muted)),
                    if (i.inUse > 0) stockInUseText(i.quantity, i.inUse, i.unit),
                  ],
                ),
              ),
              Text(
                '${stockQty(i.total)} ${i.unit}',
                style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: StockColors.tealDark),
              ),
              if (stockCanUse(isAdmin: widget.isAdmin) && i.usable) ...[
                const SizedBox(width: 8),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: StockColors.tealDark,
                    side: const BorderSide(color: StockColors.teal),
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: () async {
                    if (await showStockUseSheet(context, i) && mounted) _load();
                  },
                  child: const Text('Utiliser', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ],
              if (stockCanExit(isAdmin: widget.isAdmin) && i.total > 0) ...[
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Sortir du stock (cassé, périmé…)',
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.logout_rounded, color: Color(0xFF9B1C1C)),
                  onPressed: () async {
                    if (await showStockExitSheet(context, i) && mounted) _load();
                  },
                ),
              ],
            ],
          ),
        ),
      ),
    ),
  );

  Widget _entryRow(StockSiteEntry e) {
    final fmt = DateFormat('dd/MM HH:mm');
    final plus = e.delta > 0;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: StockColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${e.label} · ${e.itemName}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                Text(
                  [
                    if (e.at != null) fmt.format(e.at!),
                    e.by,
                    if (e.ref != null) e.ref!,
                    if (e.type == 'inventaire') '${stockQty(e.before)} → ${stockQty(e.after)}',
                    if (e.note != null) e.note!,
                  ].join(' · '),
                  style: const TextStyle(fontSize: 11.5, color: StockColors.muted),
                ),
              ],
            ),
          ),
          Text(
            e.delta == 0 ? '⏳' : '${plus ? '+' : '−'}${stockQty(e.delta.abs())}',
            style: TextStyle(fontWeight: FontWeight.w800, color: plus ? StockColors.ok : StockColors.warn),
          ),
        ],
      ),
    );
  }
}

/// Ouvre l'inventaire de départ d'un bâtiment (stock.livrer) : true s'il a été enregistré.
/// Aussi depuis l'écran « Inventaires ».
Future<bool> showStockStartInventorySheet(
  BuildContext context, {
  required String farmId,
  required String farmName,
  StockSiteItem? current,
}) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: StockColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => _InventorySheet(farmId: farmId, farmName: farmName, current: current),
    ) ==
    true;

/// Inventaire de départ d'un article dans un bâtiment : la quantité saisie REMPLACE celle
/// enregistrée (l'ancienne valeur reste dans le journal).
class _InventorySheet extends StatefulWidget {
  final String farmId;
  final String farmName;
  final StockSiteItem? current;

  const _InventorySheet({required this.farmId, required this.farmName, this.current});

  @override
  State<_InventorySheet> createState() => _InventorySheetState();
}

class _InventorySheetState extends State<_InventorySheet> {
  late final _qty = TextEditingController(text: widget.current == null ? '' : stockQty(widget.current!.quantity));
  late final _lot = TextEditingController(
    text: widget.current == null || widget.current!.noLot ? '' : widget.current!.lotNumber,
  );
  final _note = TextEditingController();
  List<StockItem>? _items;
  String? _itemId;
  String? _error;

  @override
  void initState() {
    super.initState();
    _itemId = widget.current?.itemId;
    if (widget.current == null) _loadItems();
  }

  @override
  void dispose() {
    _qty.dispose();
    _lot.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _loadItems() async {
    try {
      final all = await StockService.instance.items();
      if (mounted) setState(() => _items = all.where((i) => i.isActive).toList());
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _save() async {
    final q = double.tryParse(_qty.text.trim().replaceAll(',', '.'));
    if (_itemId == null) {
      setState(() => _error = 'Choisissez l\'article');
      return;
    }
    if (q == null || q < 0) {
      setState(() => _error = 'Quantité invalide');
      return;
    }
    try {
      await runBlocking(
        context,
        () => StockService.instance.setSiteInventory(
          widget.farmId,
          itemId: _itemId!,
          lotNumber: _lot.text.trim().isEmpty ? null : _lot.text.trim(),
          quantity: q,
          note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final cur = widget.current;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Inventaire', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            Text(
              '${widget.farmName} · la quantité saisie remplace celle enregistrée',
              style: const TextStyle(color: StockColors.muted),
            ),
            const SizedBox(height: 14),
            if (cur != null)
              Text(
                '${cur.itemName}${cur.noLot ? '' : ' · lot ${cur.lotNumber}'} : ${stockQty(cur.quantity)} ${cur.unit} '
                'enregistrés',
                style: const TextStyle(fontWeight: FontWeight.w700),
              )
            else if (_items == null && _error == null)
              const Center(child: CircularProgressIndicator(color: StockColors.teal))
            else
              DropdownButtonFormField<String>(
                initialValue: _itemId,
                isExpanded: true,
                decoration: stockInput('Matériel'),
                hint: Text((_items ?? []).isEmpty ? 'Aucun matériel' : 'Choisir'),
                items: [
                  for (final i in _items ?? <StockItem>[])
                    DropdownMenuItem(value: i.id, child: Text('${i.categoryIcon ?? ''} ${i.name}')),
                ],
                onChanged: (v) => setState(() => _itemId = v),
              ),
            if (cur == null) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _lot,
                textCapitalization: TextCapitalization.characters,
                decoration: stockInput('N° de lot (facultatif)'),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _qty,
              autofocus: cur != null,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: stockInput('Quantité présente dans le bâtiment'),
            ),
            const SizedBox(height: 12),
            TextField(controller: _note, decoration: stockInput('Remarque (facultatif)')),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: Color(0xFF9B1C1C))),
            ],
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: StockColors.teal,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _save,
              child: const Text('Enregistrer l\'inventaire'),
            ),
          ],
        ),
      ),
    );
  }
}
