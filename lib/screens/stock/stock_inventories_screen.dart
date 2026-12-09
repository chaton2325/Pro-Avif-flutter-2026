import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/farm.dart';
import '../../models/stock.dart';
import '../../services/mongo_service.dart';
import '../../services/permission_service.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/blocking_loader.dart';
import '../../widgets/stock_widgets.dart';

const _red = Color(0xFF9B1C1C);
const _blue = Color(0xFF1E5A96);

bool get _canRequest => PermissionService.instance.isAdmin || PermissionService.instance.can('stock.inventaire');

/// Inventaire de départ (direct, sans validation) : stock.livrer.
bool get _canStart => PermissionService.instance.isAdmin || PermissionService.instance.can('stock.livrer');
bool get _canValidate =>
    PermissionService.instance.isAdmin || PermissionService.instance.can('stock.inventaire.valider');

(String, Color, Color) _status(StockInventory i) => i.validated && i.direct
    ? ('DE DÉPART', StockColors.okTint, StockColors.ok)
    : i.validated
    ? ('VALIDÉ', StockColors.okTint, StockColors.ok)
    : i.rejected
    ? ('REFUSÉ', const Color(0xFFFBE9E9), _red)
    : ('À VALIDER', const Color(0xFFEAF2FB), _blue);

String _signed(double v) => v > 0 ? '+${stockQty(v)}' : stockQty(v);

/// Inventaires des bâtiments : DEMANDER (stock.inventaire, bouton « Demander un inventaire »),
/// puis VALIDER ou refuser (stock.inventaire.valider). Validé : les quantités comptées
/// remplacent le stock du bâtiment. Onglets À valider / Validés / Refusés, paginés.
class StockInventoriesScreen extends StatefulWidget {
  const StockInventoriesScreen({super.key});

  @override
  State<StockInventoriesScreen> createState() => _StockInventoriesScreenState();
}

class _StockInventoriesScreenState extends State<StockInventoriesScreen> with SingleTickerProviderStateMixin {
  static const _keys = ['pending', 'validated', 'rejected'];
  static const _page = 30;
  final _api = StockService.instance;
  late final TabController _tabs = TabController(length: _keys.length, vsync: this);
  final Map<String, List<StockInventory>> _items = {};
  final Map<String, int> _totals = {};
  Map<String, int> _counts = {};
  final Set<String> _loadingMore = {};
  String? _error;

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
      final res = await Future.wait(_keys.map((k) => _api.inventories(status: k, limit: _page)));
      if (!mounted) return;
      setState(() {
        for (var i = 0; i < _keys.length; i++) {
          final (total, counts, items) = res[i];
          _items[_keys[i]] = items;
          _totals[_keys[i]] = total;
          _counts = counts;
        }
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _more(String key) async {
    if (_loadingMore.contains(key)) return;
    setState(() => _loadingMore.add(key));
    try {
      final (total, counts, items) = await _api.inventories(status: key, skip: _items[key]!.length, limit: _page);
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
    final done = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const StockInventoryNewScreen()),
    );
    if (done == true && mounted) {
      _tabs.animateTo(0);
      _load();
    }
  }

  /// Inventaire de départ : le même écran (tout le catalogue, on compte), appliqué tout de suite.
  Future<void> _start() async {
    final done = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => const StockInventoryNewScreen(direct: true)),
    );
    if (done == true && mounted) {
      _tabs.animateTo(1);
      _load();
    }
  }

  Future<void> _open(StockInventory i) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => StockInventoryDetailScreen(inventoryId: i.id)),
    );
    if (changed == true && mounted) _load();
  }

  Widget _card(StockInventory i) {
    final (tag, bg, fg) = _status(i);
    final when = i.createdAt == null ? '' : DateFormat('dd/MM/yy HH:mm').format(i.createdAt!);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _open(i),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: StockColors.border),
            ),
            child: Row(
              children: [
                const Icon(Icons.fact_check_outlined, color: StockColors.tealDark, size: 28),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('🏠 ${i.farmName}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                      const SizedBox(height: 2),
                      Text(
                        [
                          i.number,
                          '${i.lines.length} article${i.lines.length > 1 ? 's' : ''} compté${i.lines.length > 1 ? 's' : ''}',
                          if (i.validated) '${i.gapsCount} écart${i.gapsCount > 1 ? 's' : ''}',
                        ].join(' · '),
                        style: const TextStyle(fontSize: 12.5, color: StockColors.muted),
                      ),
                      Text(
                        'Demandé par ${i.createdBy ?? '?'}${when.isEmpty ? '' : ' · $when'}',
                        style: const TextStyle(fontSize: 12, color: StockColors.muted),
                      ),
                    ],
                  ),
                ),
                StockTag(tag, background: bg, foreground: fg),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _list(String key) {
    final items = _items[key] ?? [];
    return RefreshIndicator(
      color: StockColors.teal,
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 160),
        children: [
          if (key == 'pending' && _canValidate && items.isNotEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 10),
              child: Text(
                'Touchez un inventaire pour voir ce qui a été compté, puis le valider ou le refuser.',
                style: TextStyle(fontSize: 12.5, color: StockColors.muted, height: 1.35),
              ),
            ),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 60),
              child: Text(
                switch (key) {
                  'pending' => 'Aucun inventaire à valider.',
                  'validated' => 'Aucun inventaire validé.',
                  _ => 'Aucun inventaire refusé.',
                },
                textAlign: TextAlign.center,
                style: const TextStyle(color: StockColors.muted),
              ),
            ),
          for (final i in items) _card(i),
          if (items.length < (_totals[key] ?? 0))
            Center(
              child: OutlinedButton.icon(
                onPressed: _loadingMore.contains(key) ? null : () => _more(key),
                icon: _loadingMore.contains(key)
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.expand_more_rounded),
                label: Text('Voir plus (${items.length}/${_totals[key]})'),
              ),
            ),
        ],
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
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Inventaires', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            Text('Compter le matériel déjà dans les bâtiments', style: TextStyle(fontSize: 12, color: Colors.white70)),
          ],
        ),
        bottom: TabBar(
          controller: _tabs,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          labelStyle: const TextStyle(fontWeight: FontWeight.w700),
          tabs: [
            Tab(text: tab('À valider', 'pending')),
            Tab(text: tab('Validés', 'validated')),
            Tab(text: tab('Refusés', 'rejected')),
          ],
        ),
      ),
      body: _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!, style: const TextStyle(color: _red)),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: _load, child: const Text('Réessayer')),
                ],
              ),
            )
          : _items.isEmpty
          ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
          : TabBarView(controller: _tabs, children: [for (final k in _keys) _list(k)]),
      floatingActionButton: _canRequest || _canStart
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (_canStart)
                  FloatingActionButton.extended(
                    heroTag: 'start-inventory',
                    backgroundColor: Colors.white,
                    foregroundColor: StockColors.tealDark,
                    onPressed: _start,
                    icon: const Icon(Icons.edit_note_rounded),
                    label: const Text('Inventaire de départ', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
                if (_canStart && _canRequest) const SizedBox(height: 10),
                if (_canRequest)
                  FloatingActionButton.extended(
                    heroTag: 'request-inventory',
                    backgroundColor: StockColors.teal,
                    foregroundColor: Colors.white,
                    onPressed: _new,
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Demander un inventaire', style: TextStyle(fontWeight: FontWeight.w800)),
                  ),
              ],
            )
          : null,
    );
  }
}

/// DEMANDER UN INVENTAIRE : un bâtiment, puis TOUS les produits du catalogue ; on saisit ce
/// qu'on a compté (en stock, pas ce qui est en utilisation). Un produit laissé vide n'est pas
/// compté et ne change pas. Envoyé « À valider ». Renvoie (pop) true si la demande est partie.
class StockInventoryNewScreen extends StatefulWidget {
  /// Inventaire de départ (stock.livrer) : appliqué tout de suite, sans validation.
  final bool direct;

  /// Bâtiment déjà choisi (ouvert depuis l'écran d'un bâtiment).
  final String? farmId;

  const StockInventoryNewScreen({super.key, this.direct = false, this.farmId});

  @override
  State<StockInventoryNewScreen> createState() => _StockInventoryNewScreenState();
}

class _StockInventoryNewScreenState extends State<StockInventoryNewScreen> {
  final _api = StockService.instance;
  final _search = TextEditingController();
  final _note = TextEditingController();
  final Map<String, TextEditingController> _qty = {}; // itemId → compté
  List<Farm>? _farms;
  List<StockItem> _items = [];
  Map<String, double> _onSite = {}; // itemId → en stock dans l'appli (bâtiment choisi)
  Farm? _farm;
  bool _loadingSite = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    _note.dispose();
    for (final c in _qty.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([MongoService().getFarms(), _api.items()]);
      final all = (r[0] as List<Farm>).where((f) => f.id != null).toList();
      // Celui qui valide voit tous les bâtiments ; un compte rattaché, seulement les siens.
      final farms =
          (PermissionService.instance.stockCentral ? all : PermissionService.instance.visibleFarms(all, (f) => f.id))
            ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      if (!mounted) return;
      setState(() {
        _farms = farms;
        _items = (r[1] as List<StockItem>).where((i) => i.isActive).toList()
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        for (final i in _items) {
          _qty[i.id] = TextEditingController();
        }
        _error = null;
      });
      final pre = farms.where((f) => f.id == widget.farmId).firstOrNull;
      if (pre != null) {
        _pickFarm(pre);
      } else if (farms.length == 1) {
        _pickFarm(farms.first);
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _pickFarm(Farm f) async {
    setState(() {
      _farm = f;
      _loadingSite = true;
    });
    try {
      final site = await _api.siteItems(f.id!);
      final m = <String, double>{};
      for (final s in site) {
        m[s.itemId] = (m[s.itemId] ?? 0) + s.quantity;
      }
      if (mounted) setState(() => _onSite = m);
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    } finally {
      if (mounted) setState(() => _loadingSite = false);
    }
  }

  double? _counted(String itemId) {
    final t = _qty[itemId]?.text.trim().replaceAll(',', '.') ?? '';
    return t.isEmpty ? null : double.tryParse(t);
  }

  List<StockItem> get _countedItems => _items.where((i) => _counted(i.id) != null).toList();

  Future<void> _send() async {
    if (_farm == null) return stockSnack(context, 'Choisissez le bâtiment');
    final bad = _items.where((i) {
      final t = _qty[i.id]!.text.trim();
      final v = _counted(i.id);
      return t.isNotEmpty && (v == null || v < 0);
    }).firstOrNull;
    if (bad != null) return stockSnack(context, '${bad.name} : quantité invalide');
    final counted = _countedItems;
    if (counted.isEmpty) return stockSnack(context, 'Saisissez ce que vous avez compté pour au moins un produit');
    final ok = await stockConfirm(
      context,
      title: widget.direct ? 'Enregistrer l\'inventaire de départ ?' : 'Envoyer l\'inventaire ?',
      lines: [
        'Êtes-vous sûr ${widget.direct ? 'd\'enregistrer l\'inventaire de départ' : 'd\'envoyer l\'inventaire'} de '
            '${_farm!.name} (${counted.length} produit${counted.length > 1 ? 's' : ''}) :',
        for (final i in counted.take(12))
          '• ${i.name} : ${stockQty(_counted(i.id)!)} ${i.unit}'
              '${(_onSite[i.id] ?? 0) != _counted(i.id) ? ' (appli : ${stockQty(_onSite[i.id] ?? 0)})' : ''}',
        if (counted.length > 12) '… et ${counted.length - 12} autre(s)',
        widget.direct
            ? 'Ces quantités remplacent TOUT DE SUITE le stock du bâtiment (sans validation).'
            : 'Il attend la validation. Une fois validé, ces quantités remplacent le stock du bâtiment.',
      ],
      confirm: widget.direct ? 'Oui, enregistrer' : 'Oui, envoyer',
    );
    if (!ok || !mounted) return;
    try {
      final inv = await runBlocking(
        context,
        () => _api.createInventory(
          farmId: _farm!.id!,
          lines: [for (final i in counted) (itemId: i.id, counted: _counted(i.id)!)],
          note: _note.text.trim().isEmpty ? null : _note.text.trim(),
          direct: widget.direct,
        ),
      );
      if (!mounted) return;
      stockSnack(
        context,
        widget.direct
            ? 'Inventaire de départ de ${_farm!.name} enregistré : le stock est à jour'
            : 'Inventaire ${inv.number} envoyé : il attend la validation',
        ok: true,
      );
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  Widget _row(StockItem i) {
    final app = _onSite[i.id] ?? 0;
    final v = _counted(i.id);
    final diff = v == null ? null : v - app;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: v != null ? StockColors.teal : StockColors.border, width: v != null ? 1.5 : 1),
      ),
      child: Row(
        children: [
          StockPhoto(fileId: i.photoFileId, fallback: i.categoryIcon ?? '📦', size: 38),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(i.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
                Text(
                  'Dans l\'appli : ${stockQty(app)} ${i.unit}',
                  style: const TextStyle(fontSize: 12, color: StockColors.muted),
                ),
                if (diff != null && diff.abs() > 1e-9)
                  Text(
                    'Écart : ${_signed(diff)} ${i.unit}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: diff < 0 ? _red : StockColors.ok,
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(
            width: 78,
            child: TextField(
              controller: _qty[i.id],
              textAlign: TextAlign.center,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
              decoration: stockInput('').copyWith(labelText: '', hintText: '—', isDense: true),
            ),
          ),
          const SizedBox(width: 6),
          // L'unité à côté du champ, pas dedans : elle cacherait le chiffre saisi.
          SizedBox(
            width: 54,
            child: Text(
              i.unit,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w700, color: StockColors.muted, fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final farms = _farms;
    final q = _search.text.trim().toLowerCase();
    final shown = _items.where((i) => q.isEmpty || i.name.toLowerCase().contains(q)).toList();
    final n = _countedItems.length;
    return Scaffold(
      backgroundColor: StockColors.surface,
      appBar: AppBar(
        backgroundColor: StockColors.tealDark,
        foregroundColor: Colors.white,
        title: Text(
          widget.direct ? 'Inventaire de départ' : 'Demander un inventaire',
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
      ),
      body: _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!, style: const TextStyle(color: _red)),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: _load, child: const Text('Réessayer')),
                ],
              ),
            )
          : farms == null
          ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
          : farms.isEmpty
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'Aucun bâtiment : votre compte n\'est rattaché à aucun bâtiment.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: StockColors.muted),
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(color: StockColors.tealTint, borderRadius: BorderRadius.circular(12)),
                  child: Text(
                    'Comptez ce qui est EN STOCK dans le bâtiment (pas ce qui est déjà ouvert / en utilisation) et '
                    'saisissez-le en face de chaque produit. Un produit laissé vide n\'est pas compté et ne change pas. '
                    '${widget.direct ? 'Vos chiffres remplacent TOUT DE SUITE ceux de l\'appli (sans validation).' : 'Après validation, vos chiffres remplacent ceux de l\'appli.'}',
                    style: const TextStyle(
                      fontSize: 13,
                      color: StockColors.tealDark,
                      fontWeight: FontWeight.w600,
                      height: 1.35,
                    ),
                  ),
                ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String>(
                  initialValue: _farm?.id,
                  isExpanded: true,
                  decoration: stockInput('Bâtiment à inventorier').copyWith(fillColor: Colors.white, filled: true),
                  items: [for (final f in farms) DropdownMenuItem(value: f.id, child: Text(f.name))],
                  onChanged: (id) => _pickFarm(farms.firstWhere((f) => f.id == id)),
                ),
                if (_farm != null) ...[
                  const SizedBox(height: 14),
                  stockSearchField(_search, 'Rechercher un produit', () => setState(() {})),
                  const SizedBox(height: 10),
                  Text(
                    'Produits du catalogue (${_items.length}) · $n compté${n > 1 ? 's' : ''}',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                  ),
                  const SizedBox(height: 8),
                  if (_loadingSite)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator(color: StockColors.teal)),
                    )
                  else
                    for (final i in shown) _row(i),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _note,
                    maxLines: 2,
                    decoration: stockInput(
                      'Remarque (facultatif)',
                      hint: 'ex. matériel trouvé dans la réserve, cartons abîmés…',
                    ).copyWith(fillColor: Colors.white, filled: true),
                  ),
                ],
              ],
            ),
      bottomNavigationBar: _farm == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: StockColors.teal,
                    minimumSize: const Size.fromHeight(52),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _loadingSite ? null : _send,
                  icon: Icon(widget.direct ? Icons.check_circle_outline_rounded : Icons.send_rounded),
                  label: Text(
                    '${widget.direct ? 'Enregistrer' : 'Envoyer'} l\'inventaire ($n produit${n > 1 ? 's' : ''})',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                  ),
                ),
              ),
            ),
    );
  }
}

/// Détail d'un inventaire : pour chaque produit, dans l'appli / compté / écart. Celui qui a
/// stock.inventaire.valider le VALIDE (les quantités comptées remplacent le stock) ou le REFUSE.
class StockInventoryDetailScreen extends StatefulWidget {
  final String inventoryId;

  const StockInventoryDetailScreen({super.key, required this.inventoryId});

  @override
  State<StockInventoryDetailScreen> createState() => _StockInventoryDetailScreenState();
}

class _StockInventoryDetailScreenState extends State<StockInventoryDetailScreen> {
  final _api = StockService.instance;
  StockInventory? _inv;
  String? _error;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final inv = await _api.inventory(widget.inventoryId);
      if (mounted) setState(() => _inv = inv);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _validate(StockInventory inv) async {
    final ok = await stockConfirm(
      context,
      title: 'Valider l\'inventaire ?',
      lines: [
        'Êtes-vous sûr de valider l\'inventaire ${inv.number} de ${inv.farmName} ?',
        for (final l in inv.lines.where((l) => l.gap.abs() > 1e-9).take(12))
          '• ${l.itemName} : ${stockQty(l.reference)} → ${stockQty(l.countedQuantity)} ${l.unit}',
        if (inv.gapsCount == 0) 'Aucun écart : rien ne change.',
        'Les quantités comptées remplacent le stock du bâtiment (écarts gardés dans son journal).',
      ],
      confirm: 'Oui, valider',
    );
    if (!ok || !mounted) return;
    try {
      final res = await runBlocking(context, () => _api.validateInventory(inv.id));
      if (!mounted) return;
      _changed = true;
      setState(() => _inv = res);
      stockSnack(context, 'Inventaire ${inv.number} validé : le stock de ${inv.farmName} est à jour', ok: true);
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  Future<void> _reject(StockInventory inv) async {
    final reason = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Refuser ${inv.number} ?'),
        content: TextField(
          controller: reason,
          autofocus: true,
          maxLines: 2,
          decoration: stockInput('Motif (obligatoire)', hint: 'ex. à recompter, chiffres incohérents…'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: _red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Refuser'),
          ),
        ],
      ),
    );
    final text = reason.text.trim();
    reason.dispose();
    if (go != true || !mounted) return;
    if (text.isEmpty) return stockSnack(context, 'Le motif est obligatoire');
    try {
      final res = await runBlocking(context, () => _api.rejectInventory(inv.id, text));
      if (!mounted) return;
      _changed = true;
      setState(() => _inv = res);
      stockSnack(context, 'Inventaire ${inv.number} refusé', ok: true);
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  Widget _line(StockInventory inv, StockInventoryLine l) {
    final gap = l.gap;
    final refLabel = inv.validated ? 'Avant' : 'Dans l\'appli';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: StockColors.border),
      ),
      child: Row(
        children: [
          StockPhoto(fileId: l.photoFileId, fallback: l.categoryIcon, size: 38),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.itemName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
                Text(
                  '$refLabel : ${stockQty(l.reference)} · compté : ${stockQty(l.countedQuantity)} ${l.unit}',
                  style: const TextStyle(fontSize: 12.5, color: StockColors.muted),
                ),
                if (inv.pending && l.currentQuantity != null && (l.currentQuantity! - l.systemQuantity).abs() > 1e-9)
                  Text(
                    'A bougé depuis la demande (${stockQty(l.systemQuantity)} à ce moment-là)',
                    style: const TextStyle(fontSize: 11.5, color: StockColors.warn),
                  ),
              ],
            ),
          ),
          gap.abs() <= 1e-9
              ? const StockTag('OK', background: StockColors.okTint, foreground: StockColors.ok)
              : StockTag(
                  '${_signed(gap)} ${l.unit}',
                  background: gap < 0 ? const Color(0xFFFBE9E9) : StockColors.okTint,
                  foreground: gap < 0 ? _red : StockColors.ok,
                ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final inv = _inv;
    final df = DateFormat('dd/MM/yy HH:mm');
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
          title: Text(
            inv == null ? 'Inventaire' : 'Inventaire ${inv.number}',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ),
        body: _error != null
            ? Center(
                child: Text(_error!, style: const TextStyle(color: _red)),
              )
            : inv == null
            ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '🏠 ${inv.farmName}',
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
                        ),
                      ),
                      () {
                        final (tag, bg, fg) = _status(inv);
                        return StockTag(tag, background: bg, foreground: fg);
                      }(),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    [
                      'Demandé par ${inv.createdBy ?? '?'}${inv.createdAt == null ? '' : ' le ${df.format(inv.createdAt!)}'}',
                      if (inv.validated)
                        'Validé par ${inv.validatedBy ?? '?'}${inv.validatedAt == null ? '' : ' le ${df.format(inv.validatedAt!)}'}',
                      if (inv.rejected)
                        'Refusé par ${inv.rejectedBy ?? '?'}${inv.rejectedAt == null ? '' : ' le ${df.format(inv.rejectedAt!)}'}',
                    ].join('\n'),
                    style: const TextStyle(fontSize: 12.5, color: StockColors.muted, height: 1.4),
                  ),
                  if (inv.rejected && inv.rejectReason != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Motif : ${inv.rejectReason}',
                      style: const TextStyle(fontSize: 13, color: _red, fontWeight: FontWeight.w700),
                    ),
                  ],
                  if (inv.note != null) ...[
                    const SizedBox(height: 8),
                    Text('Remarque : ${inv.note}', style: const TextStyle(fontSize: 13)),
                  ],
                  const SizedBox(height: 14),
                  Text(
                    '${inv.lines.length} produit${inv.lines.length > 1 ? 's' : ''} compté${inv.lines.length > 1 ? 's' : ''}'
                    ' · ${inv.gapsCount} écart${inv.gapsCount > 1 ? 's' : ''}',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                  ),
                  const SizedBox(height: 8),
                  for (final l in inv.lines) _line(inv, l),
                ],
              ),
        bottomNavigationBar: inv != null && inv.pending && _canValidate
            ? SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: _red,
                            minimumSize: const Size.fromHeight(52),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: () => _reject(inv),
                          icon: const Icon(Icons.block_rounded),
                          label: const Text('Refuser'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: StockColors.teal,
                            minimumSize: const Size.fromHeight(52),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: () => _validate(inv),
                          icon: const Icon(Icons.check_circle_outline_rounded),
                          label: const Text('Valider l\'inventaire', style: TextStyle(fontWeight: FontWeight.w800)),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            : null,
      ),
    );
  }
}
