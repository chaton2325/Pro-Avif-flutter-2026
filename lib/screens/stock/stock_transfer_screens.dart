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
import 'stock_settings_screen.dart' show showStockDriverSheet;

/// État d'un envoi (une ou plusieurs lignes) : ce qui attend encore quelqu'un passe d'abord.
(String, Color, Color) _transferTag(List<StockTransfer> lines) => lines.any((t) => t.isPending)
    ? ('À EXPÉDIER', const Color(0xFFE8F0FE), const Color(0xFF1A56DB))
    : lines.any((t) => t.inTransit)
    ? ('EN ROUTE', StockColors.warnTint, StockColors.warn)
    : lines.every((t) => t.isRejected)
    ? ('REFUSÉ', const Color(0xFFFBE9E9), const Color(0xFF9B1C1C))
    : lines.any((t) => t.gap > 0)
    ? ('ÉCART', const Color(0xFFFBE9E9), const Color(0xFF9B1C1C))
    : ('REÇU', StockColors.okTint, StockColors.ok);

/// Carte d'un ENVOI des bâtiments (comme une expédition du magasin) : tous les produits
/// créés ensemble sur une seule carte. Un seul produit : la carte du transfert.
Widget stockTransferGroupCard(List<StockTransfer> lines, {VoidCallback? onTap}) {
  if (lines.length == 1) return stockTransferCard(lines.first, onTap: onTap);
  final t = lines.first;
  final (tag, bg, fg) = _transferTag(lines);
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
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '${t.toStore ? '↩ Retour au magasin' : '⇄ Envoi'} · ${lines.length} produits',
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                    ),
                  ),
                  StockTag(tag, background: bg, foreground: fg),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                [
                  '${t.fromFarmName} → ${t.toStore ? '🏬 ' : ''}${t.destination}',
                  if (t.createdAt != null) DateFormat('dd/MM').format(t.createdAt!),
                  if (t.driverName != null) '🚚 ${t.driverName}',
                ].join(' · '),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: StockColors.muted),
              ),
              const SizedBox(height: 8),
              for (final l in lines.take(4))
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      StockPhoto(fileId: l.photoFileId, fallback: l.categoryIcon, size: 28),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l.itemName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                        ),
                      ),
                      Text(
                        '${stockQty(l.quantity)} ${l.unit}',
                        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                ),
              if (lines.length > 4)
                Text(
                  '+ ${lines.length - 4} autre${lines.length - 4 > 1 ? 's' : ''}…',
                  style: const TextStyle(fontSize: 12, color: StockColors.muted),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Carte d'un transfert : article, départ → destination, chauffeur, état.
Widget stockTransferCard(StockTransfer t, {VoidCallback? onTap}) {
  final (tag, bg, fg) = _transferTag([t]);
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
              StockPhoto(fileId: t.photoFileId, fallback: t.categoryIcon, size: 44),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${t.toStore ? '↩' : '⇄'} ${t.itemName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                    ),
                    Text(
                      [
                        '${t.fromFarmName} → ${t.toStore ? '🏬 ' : ''}${t.destination}',
                        if (t.createdAt != null) DateFormat('dd/MM').format(t.createdAt!),
                        if (t.driverName != null) '🚚 ${t.driverName}',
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
                  Text('${stockQty(t.quantity)} ${t.unit}', style: const TextStyle(fontWeight: FontWeight.w800)),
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

/// Mouvement de matériel (maquette écran 23) : depuis un bâtiment, ↩ retour au magasin ou
/// ⇄ vers un autre bâtiment. Le matériel quitte aussitôt le bâtiment et part « EN ROUTE ».
class StockTransferFormScreen extends StatefulWidget {
  final String? fromFarmId;
  final bool isAdmin;

  const StockTransferFormScreen({super.key, this.fromFarmId, this.isAdmin = false});

  @override
  State<StockTransferFormScreen> createState() => _StockTransferFormScreenState();
}

/// Une ligne du mouvement : un matériel présent dans le bâtiment (tous lots additionnés) et la
/// quantité qui part. On ne choisit pas le lot : le serveur prend ceux qui périment le plus tôt.
class _MoveLine {
  final StockSiteItem what;
  final TextEditingController qty;

  _MoveLine(this.what) : qty = TextEditingController(text: stockQty(what.quantity));

  double? get quantity => double.tryParse(qty.text.trim().replaceAll(',', '.'));

  String? get problem {
    final q = quantity;
    if (q == null || q <= 0) return 'Quantité invalide';
    if (q > what.quantity) return 'Au plus ${stockQty(what.quantity)}';
    return null;
  }
}

String _siteKey(StockSiteItem i) => '${i.itemId}|${i.lotNumber}';

class _StockTransferFormScreenState extends State<StockTransferFormScreen> {
  final _api = StockService.instance;
  final List<_MoveLine> _lines = [];
  final _reason = TextEditingController();
  bool _toStore = true;
  List<Farm>? _farms; // départ : les bâtiments du compte (rattaché) ou tous
  List<Farm> _allFarms = []; // destination : n'importe quel bâtiment
  List<StockLocation> _stores = [];
  List<StockDriver> _drivers = [];
  List<StockSiteItem>? _onSite;
  late String? _fromId = widget.fromFarmId;
  String? _toFarmId;
  String? _toStoreId;
  String? _driverId;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final l in _lines) {
      l.qty.dispose();
    }
    _reason.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([MongoService().getFarms(), _api.locations(type: 'magasin'), _api.drivers()]);
      if (!mounted) return;
      setState(() {
        _allFarms = (r[0] as List<Farm>).where((f) => f.id != null).toList()
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        _farms = PermissionService.instance.visibleFarms(_allFarms, (f) => f.id);
        _stores = (r[1] as List<StockLocation>).where((l) => l.isActive).toList();
        if (_stores.length == 1) _toStoreId = _stores.first.id;
        _drivers = r[2] as List<StockDriver>;
        _error = null;
      });
      if (_fromId != null) await _loadSite();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _loadSite() async {
    final id = _fromId;
    if (id == null) return;
    setState(() {
      _onSite = null;
      for (final l in _lines) {
        l.qty.dispose();
      }
      _lines.clear();
    });
    try {
      // Un matériel = une ligne, tous lots additionnés (seulement ce qui est EN STOCK).
      final merged = <String, StockSiteItem>{};
      for (final i in await _api.siteItems(id)) {
        if (i.quantity <= 0) continue;
        final before = merged[i.itemId]?.quantity ?? 0;
        merged[i.itemId] = StockSiteItem(
          farmId: i.farmId,
          farmName: i.farmName,
          itemId: i.itemId,
          itemName: i.itemName,
          unit: i.unit,
          photoFileId: i.photoFileId,
          categoryIcon: i.categoryIcon,
          lotNumber: 'SANS-LOT',
          quantity: before + i.quantity,
          consumable: i.consumable,
        );
      }
      final items = merged.values.toList()
        ..sort((a, b) => a.itemName.toLowerCase().compareTo(b.itemName.toLowerCase()));
      if (mounted && _fromId == id) {
        setState(() {
          _onSite = items;
          if (items.length == 1) _lines.add(_MoveLine(items.first));
        });
      }
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  Future<void> _newDriver() async {
    final created = await showStockDriverSheet(context);
    if (created == null || !mounted) return;
    setState(() {
      _drivers.add(created);
      _driverId = created.id;
    });
    stockSnack(context, 'Chauffeur « ${created.name} » créé', ok: true);
  }

  Future<void> _addWhat() async {
    final picked = await showStockMultiPicker<StockSiteItem>(
      context,
      title: 'Matériel qui part',
      items: _onSite ?? [],
      keyOf: _siteKey,
      labelOf: (i) => i.itemName,
      subtitleOf: (i) => i.noLot ? '' : 'lot ${i.lotNumber}',
      trailingOf: (i) => '${stockQty(i.quantity)} ${i.unit} sur place',
      photoOf: (i) => i.photoFileId,
      iconOf: (i) => i.categoryIcon,
      already: {for (final l in _lines) _siteKey(l.what)},
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    setState(() => _lines.addAll(picked.map(_MoveLine.new)));
  }

  bool get _ready =>
      _fromId != null &&
      _lines.isNotEmpty &&
      _lines.every((l) => l.problem == null) &&
      (_toStore ? _toStoreId != null : _toFarmId != null);

  Future<void> _submit() async {
    if (!_ready) return;
    final from = _farms!.firstWhere((f) => f.id == _fromId).name;
    final to = _toStore
        ? '🏬 ${_stores.firstWhere((s) => s.id == _toStoreId).name}'
        : _allFarms.firstWhere((f) => f.id == _toFarmId).name;
    final ok = await stockConfirm(
      context,
      title: _toStore ? 'Créer ce retour au magasin ?' : 'Créer ce transfert ?',
      lines: [
        'Êtes-vous sûr de vouloir envoyer de $from vers $to :',
        for (final l in _lines) '• ${stockQty(l.quantity!)} ${l.what.unit} de ${l.what.itemName}',
        "Il sera « À expédier » : le matériel quittera $from quand l'expédition sera validée.",
      ],
      confirm: 'Oui, créer',
    );
    if (!ok || !mounted) return;
    try {
      final created = await runBlocking(
        context,
        () => _api.createTransfers(
          fromFarmId: _fromId!,
          lines: [for (final l in _lines) (itemId: l.what.itemId, lotNumber: null, quantity: l.quantity!)],
          toFarmId: _toStore ? null : _toFarmId,
          toLocationId: _toStore ? _toStoreId : null,
          driverId: _driverId,
          reason: _reason.text.trim().isEmpty ? null : _reason.text.trim(),
        ),
      );
      if (mounted) Navigator.pop(context, created);
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final farms = _farms;
    return Scaffold(
      backgroundColor: StockColors.surface,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        foregroundColor: StockColors.ink,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Mouvement de matériel', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            Text('Retour sur stock / bâtiment → bâtiment', style: TextStyle(fontSize: 12, color: StockColors.muted)),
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
          : farms == null
          ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: true, label: Text('↩ Retour au magasin')),
                    ButtonSegment(value: false, label: Text('⇄ Vers un bâtiment')),
                  ],
                  selected: {_toStore},
                  showSelectedIcon: false,
                  onSelectionChanged: (v) => setState(() => _toStore = v.first),
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: _fromId,
                  isExpanded: true,
                  decoration: stockInput('Depuis le bâtiment'),
                  items: [for (final f in farms) DropdownMenuItem(value: f.id!, child: Text(f.name))],
                  onChanged: (v) {
                    setState(() {
                      _fromId = v;
                      if (_toFarmId == v) _toFarmId = null;
                    });
                    _loadSite();
                  },
                ),
                if (_fromId != null) ...[const SizedBox(height: 14), _whatField()],
                const SizedBox(height: 14),
                if (_toStore)
                  DropdownButtonFormField<String>(
                    initialValue: _toStoreId,
                    isExpanded: true,
                    decoration: stockInput('Vers le magasin'),
                    items: [for (final s in _stores) DropdownMenuItem(value: s.id, child: Text('🏬 ${s.name}'))],
                    onChanged: (v) => setState(() => _toStoreId = v),
                  )
                else
                  DropdownButtonFormField<String>(
                    initialValue: _toFarmId,
                    isExpanded: true,
                    decoration: stockInput('Vers le bâtiment'),
                    items: [
                      for (final f in _allFarms.where((f) => f.id != _fromId))
                        DropdownMenuItem(value: f.id!, child: Text(f.name)),
                    ],
                    onChanged: (v) => setState(() => _toFarmId = v),
                  ),
                const SizedBox(height: 14),
                DropdownButtonFormField<String?>(
                  initialValue: _driverId,
                  isExpanded: true,
                  decoration: stockInput('Chauffeur (facultatif)'),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('— Sans chauffeur —')),
                    for (final d in _drivers) DropdownMenuItem<String?>(value: d.id, child: Text(d.name)),
                  ],
                  onChanged: (v) => setState(() => _driverId = v),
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
                TextField(
                  controller: _reason,
                  decoration: stockInput('Motif (facultatif)', hint: 'ex. fin de bande, panne…'),
                ),
                const SizedBox(height: 12),
                Text(
                  _toStore
                      ? "Il attend « À expédier » : le matériel quitte le bâtiment quand l'expédition est validée, "
                            'puis entre dans le stock du magasin quand il y est réceptionné.'
                      : "Il attend « À expédier » : le matériel quitte le bâtiment quand l'expédition est validée, "
                            'puis le bâtiment de destination confirme son arrivée.',
                  style: const TextStyle(fontSize: 12, color: StockColors.muted, height: 1.35),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: StockColors.teal,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _ready ? _submit : null,
                  icon: const Icon(Icons.local_shipping_outlined),
                  label: Text(_toStore ? 'Créer le retour' : 'Créer le transfert'),
                ),
              ],
            ),
    );
  }

  Widget _whatField() {
    final items = _onSite;
    if (items == null) return const Center(child: CircularProgressIndicator(color: StockColors.teal));
    if (items.isEmpty) {
      return const Text(
        'Aucun matériel enregistré dans ce bâtiment (faites d\'abord son inventaire).',
        style: TextStyle(color: StockColors.muted),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'MATÉRIEL QUI PART (${_lines.length})',
          style: const TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            letterSpacing: .6,
            color: StockColors.muted,
          ),
        ),
        const SizedBox(height: 8),
        for (var n = 0; n < _lines.length; n++) _moveCard(n),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: StockColors.teal,
            side: const BorderSide(color: StockColors.teal),
            padding: const EdgeInsets.symmetric(vertical: 13),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onPressed: _lines.length >= items.length ? null : _addWhat,
          icon: const Icon(Icons.playlist_add_rounded),
          label: Text(_lines.isEmpty ? 'Choisir le matériel' : 'Ajouter d\'autre matériel'),
        ),
      ],
    );
  }

  Widget _moveCard(int n) {
    final l = _lines[n];
    final w = l.what;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(10, 8, 4, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: StockColors.border),
      ),
      child: Row(
        children: [
          StockPhoto(fileId: w.photoFileId, fallback: w.categoryIcon, size: 40),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(w.itemName, style: const TextStyle(fontWeight: FontWeight.w800)),
                Text(
                  [if (!w.noLot) 'lot ${w.lotNumber}', '${stockQty(w.quantity)} ${w.unit} sur place'].join(' · '),
                  style: const TextStyle(fontSize: 12, color: StockColors.muted),
                ),
                // Erreur sous le nom (pleine largeur) : dans le petit champ elle serait coupée.
                if (l.problem != null) Text(l.problem!, style: const TextStyle(fontSize: 12, color: Color(0xFFB42318))),
              ],
            ),
          ),
          // L'unité est écrite À CÔTÉ du champ, pas dedans : elle ne cache plus le nombre saisi.
          SizedBox(
            width: 84,
            child: TextField(
              controller: l.qty,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.center,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              onChanged: (_) => setState(() {}),
              decoration: stockInput('Qté').copyWith(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
                enabledBorder: l.problem == null
                    ? null
                    : OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: Color(0xFFB42318)),
                      ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 56),
            child: Text(
              w.unit,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: StockColors.muted, fontWeight: FontWeight.w600),
            ),
          ),
          IconButton(
            tooltip: 'Retirer',
            icon: const Icon(Icons.close_rounded, size: 20, color: StockColors.muted),
            onPressed: () => setState(() => _lines.removeAt(n).qty.dispose()),
          ),
        ],
      ),
    );
  }
}

/// Détail d'un transfert et confirmation d'arrivée (maquette écran 24) : quantité reçue,
/// état, remarque obligatoire en cas d'écart. Un retour au magasin rentre alors en stock.
class StockTransferDetailScreen extends StatefulWidget {
  final String transferId;
  final bool canReceive;

  const StockTransferDetailScreen({super.key, required this.transferId, this.canReceive = false});

  @override
  State<StockTransferDetailScreen> createState() => _StockTransferDetailScreenState();
}

class _StockTransferDetailScreenState extends State<StockTransferDetailScreen> {
  final _api = StockService.instance;
  final Map<String, TextEditingController> _qtys = {}; // quantité reçue par produit en route
  final _note = TextEditingController();
  String _state = 'bon';
  StockTransfer? _t;
  List<StockTransfer>? _group; // tout l'envoi (produits créés ensemble), lui compris
  bool _changed = false;

  bool get _canShip => PermissionService.instance.isAdmin || PermissionService.instance.can('stock.expedier');
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _qtys.values) {
      c.dispose();
    }
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final t = await _api.transfer(widget.transferId);
      final group = await _api.transferGroup(widget.transferId); // tout l'envoi, lui compris
      if (!mounted) return;
      setState(() {
        _t = t;
        _group = group;
        for (final g in group.where((g) => g.inTransit)) {
          _qtys.putIfAbsent(g.id, () => TextEditingController(text: stockQty(g.quantity)));
        }
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _ship(StockTransfer t, List<StockTransfer> group) async {
    final ok = await stockConfirm(
      context,
      title: "Valider l'expédition ?",
      lines: [
        'De ${t.fromFarmName} vers ${t.destination} :',
        for (final g in group)
          '• ${stockQty(g.quantity)} ${g.unit} de ${g.itemName}'
              '${g.lotNumber == 'SANS-LOT' ? '' : ' (lot ${g.lotNumber})'}',
        'Le matériel quitte ${t.fromFarmName} et part « En route ».',
      ],
      confirm: 'Oui, expédier',
    );
    if (!ok || !mounted) return;
    try {
      await runBlocking(context, () => _api.shipTransfer(t.id));
      if (!mounted) return;
      _changed = true;
      stockSnack(context, 'Expédition validée : en route vers ${t.destination}', ok: true);
      await _load();
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  Future<void> _reject(StockTransfer t, List<StockTransfer> group) async {
    final reason = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(group.length > 1 ? 'Refuser ces ${group.length} transferts ?' : 'Refuser ${t.number} ?'),
        content: TextField(
          controller: reason,
          autofocus: true,
          maxLines: 2,
          decoration: stockInput('Motif (obligatoire)', hint: 'ex. pas de chauffeur, matériel nécessaire ici…'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFF9B1C1C)),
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
      await runBlocking(context, () => _api.rejectTransfer(t.id, text));
      if (!mounted) return;
      _changed = true;
      stockSnack(context, 'Transfert refusé : rien n\'a bougé', ok: true);
      await _load();
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  Widget _pendingBlock(StockTransfer t) {
    final group = (_group ?? [t]).where((g) => g.isPending).toList();
    return _box(
      color: const Color(0xFFE8F0FE),
      border: const Color(0xFFB6CCF5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'À expédier',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: Color(0xFF1A56DB)),
          ),
          const SizedBox(height: 4),
          Text(
            group.length > 1
                ? "Ces ${group.length} matériels partent ensemble. Rien n'a encore quitté ${t.fromFarmName} :"
                : "Rien n'a encore quitté ${t.fromFarmName}.",
            style: const TextStyle(fontSize: 13, color: StockColors.muted),
          ),
          if (group.length > 1)
            for (final g in group)
              Text(
                '• ${g.number} · ${stockQty(g.quantity)} ${g.unit} ${g.itemName}'
                '${g.lotNumber == 'SANS-LOT' ? '' : ' (lot ${g.lotNumber})'}',
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
          const SizedBox(height: 12),
          if (_canShip) ...[
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: StockColors.teal,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () => _ship(t, group),
              icon: const Icon(Icons.local_shipping_outlined),
              label: Text(group.length > 1 ? "Valider l'expédition (${group.length})" : "Valider l'expédition"),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF9B1C1C),
                side: const BorderSide(color: Color(0xFFE3B4B4)),
                padding: const EdgeInsets.symmetric(vertical: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () => _reject(t, group),
              icon: const Icon(Icons.close_rounded),
              label: const Text('Refuser'),
            ),
          ] else
            const Text(
              "En attente de la validation de l'expédition (permission « Expédition : valider »).",
              style: TextStyle(fontSize: 13, color: StockColors.muted),
            ),
        ],
      ),
    );
  }

  Widget _rejectedBlock(StockTransfer t) {
    final fmt = DateFormat("dd/MM/yyyy 'à' HH:mm");
    return _box(
      color: const Color(0xFFFBE9E9),
      border: const Color(0xFFF0C4C4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            "Refusé : rien n'a bougé",
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: Color(0xFF9B1C1C)),
          ),
          const SizedBox(height: 8),
          _line('Par', '${t.rejectedBy ?? '?'}${t.rejectedAt == null ? '' : ' le ${fmt.format(t.rejectedAt!)}'}'),
          if (t.rejectedNote != null) _line('Motif', t.rejectedNote!),
        ],
      ),
    );
  }

  double? _receivedOf(String id) => double.tryParse((_qtys[id]?.text ?? '').trim().replaceAll(',', '.'));

  /// Réception de tout ce qui est en route dans l'envoi, en une fois.
  Future<void> _receive(List<StockTransfer> lines) async {
    String? problem;
    var gap = false;
    for (final l in lines) {
      final q = _receivedOf(l.id);
      if (q == null || q < 0) {
        problem = '${l.itemName} : quantité invalide';
      } else if (q > l.quantity) {
        problem = '${l.itemName} : au plus ${stockQty(l.quantity)} ${l.unit} (envoyé)';
      } else if (q < l.quantity) {
        gap = true;
      }
      if (problem != null) break;
    }
    if (problem == null && (gap || _state != 'bon') && _note.text.trim().isEmpty) {
      problem = 'Expliquez l\'écart ou l\'état dans la remarque';
    }
    if (problem != null) {
      stockSnack(context, problem);
      return;
    }
    final t = lines.first;
    final ok = await stockConfirm(
      context,
      title: 'Confirmer la réception ?',
      lines: [
        t.toStore ? 'Arrivé au magasin ${t.destination} :' : 'Arrivé à ${t.destination} :',
        for (final l in lines) '• ${stockQty(_receivedOf(l.id)!)} / ${stockQty(l.quantity)} ${l.unit} de ${l.itemName}',
        if (_state != 'bon') 'État : ${stockArrivalStates[_state] ?? _state}',
        if (t.toStore) 'Le matériel entre dans le stock du magasin.',
      ],
      confirm: 'Oui, confirmer',
    );
    if (!ok || !mounted) return;
    try {
      await runBlocking(
        context,
        () => _api.receiveTransferGroup(
          t.id,
          quantities: {for (final l in lines) l.id: _receivedOf(l.id)!},
          state: _state,
          note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        ),
      );
      if (!mounted) return;
      _changed = true;
      stockSnack(
        context,
        t.toStore ? 'Arrivée confirmée : le matériel est entré dans le stock du magasin' : 'Arrivée confirmée',
        ok: true,
      );
      await _load();
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = _t;
    final group = _group ?? [if (t != null) t];
    final fmt = DateFormat("dd/MM/yyyy 'à' HH:mm");
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, _changed);
      },
      child: Scaffold(
        backgroundColor: StockColors.surface,
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          foregroundColor: StockColors.ink,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                group.length > 1 ? '${group.first.number} → ${group.last.number}' : (t?.number ?? 'Transfert'),
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
              ),
              if (t != null)
                Text(
                  (t.toStore ? 'Retour au magasin' : 'Transfert entre bâtiments') +
                      (group.length > 1 ? ' · ${group.length} produits' : ''),
                  style: const TextStyle(fontSize: 12, color: StockColors.muted),
                ),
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
            : t == null
            ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
                children: [
                  _box(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (group.length > 1) ...[
                          Text(
                            '${group.length} produits dans cet envoi',
                            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 8),
                          for (final g in group) _productLine(g),
                        ] else
                          Row(
                            children: [
                              StockPhoto(fileId: t.photoFileId, fallback: t.categoryIcon, size: 56),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  t.itemName + (t.lotNumber == 'SANS-LOT' ? '' : ' · lot ${t.lotNumber}'),
                                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                                ),
                              ),
                              Text(
                                '${stockQty(t.quantity)} ${t.unit}',
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: StockColors.tealDark,
                                ),
                              ),
                            ],
                          ),
                        const Divider(height: 22),
                        _line('Depuis', t.fromFarmName),
                        _line('Vers', '${t.toStore ? '🏬 ' : ''}${t.destination}'),
                        _line('Chauffeur', t.driverName ?? '—'),
                        _line('Créé', '${t.createdAt == null ? '' : fmt.format(t.createdAt!)} par ${t.createdBy}'),
                        if (t.shippedAt != null)
                          _line('Parti', '${fmt.format(t.shippedAt!)} par ${t.shippedBy ?? '?'}'),
                        if (t.reason != null) _line('Motif', t.reason!),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (group.any((g) => g.isPending)) ...[
                    _pendingBlock(group.firstWhere((g) => g.isPending)),
                    const SizedBox(height: 12),
                  ],
                  if (group.any((g) => g.isRejected)) ...[
                    _rejectedBlock(group.firstWhere((g) => g.isRejected)),
                    const SizedBox(height: 12),
                  ],
                  if (group.any((g) => g.inTransit)) ...[
                    if (t.toStore ? PermissionService.instance.canReceiveReturn : widget.canReceive)
                      _receiveForm(group.where((g) => g.inTransit).toList())
                    else
                      Text(
                        t.toStore
                            ? 'En attente de la réception au magasin (permission « Réception au magasin »).'
                            : 'En attente de la confirmation de ${t.destination}.',
                        style: const TextStyle(color: StockColors.muted),
                      ),
                    const SizedBox(height: 12),
                  ],
                  for (final g in group.where((g) => !g.isPending && !g.isRejected && !g.inTransit)) ...[
                    _receivedBlock(g, named: group.length > 1),
                    const SizedBox(height: 8),
                  ],
                ],
              ),
      ),
    );
  }

  Widget _box({required Widget child, Color color = Colors.white, Color border = StockColors.border}) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: border),
    ),
    child: child,
  );

  Widget _line(String k, String v) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 84,
          child: Text(k, style: const TextStyle(color: StockColors.muted, fontSize: 13)),
        ),
        Expanded(
          child: Text(v, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        ),
      ],
    ),
  );

  Widget _receiveForm(List<StockTransfer> lines) {
    final t = lines.first;
    final gap = lines.any((l) => (_receivedOf(l.id) ?? l.quantity) < l.quantity);
    return _box(
      color: StockColors.warnTint,
      border: const Color(0xFFF1D28F),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            t.toStore ? 'Confirmer l\'arrivée au magasin' : 'Confirmer l\'arrivée à ${t.destination}',
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
          ),
          const SizedBox(height: 4),
          const Text(
            'Quantité reçue pour chaque produit (déjà remplie avec ce qui a été envoyé).',
            style: TextStyle(fontSize: 12, color: StockColors.muted),
          ),
          const SizedBox(height: 10),
          for (final l in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  StockPhoto(fileId: l.photoFileId, fallback: l.categoryIcon, size: 36),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(l.itemName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                        Text(
                          'Envoyé : ${stockQty(l.quantity)} ${l.unit}',
                          style: const TextStyle(fontSize: 12, color: StockColors.muted),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(
                    width: 84,
                    child: TextField(
                      controller: _qtys[l.id],
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                      onChanged: (_) => setState(() {}),
                      decoration: stockInput('Reçu').copyWith(
                        isDense: true,
                        fillColor: Colors.white,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 56),
                    child: Text(
                      l.unit,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: StockColors.muted, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 4),
          DropdownButtonFormField<String>(
            initialValue: _state,
            isExpanded: true,
            decoration: stockInput('État à l\'arrivée').copyWith(fillColor: Colors.white, filled: true),
            items: [for (final e in stockArrivalStates.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) => setState(() => _state = v ?? 'bon'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _note,
            maxLines: 2,
            decoration: stockInput(
              'Remarque',
              hint: 'ex. 1 pulvérisateur en panne…',
            ).copyWith(fillColor: Colors.white, filled: true),
          ),
          if (gap) ...[
            const SizedBox(height: 8),
            const Text(
              'Il manque du matériel : l\'écart sera signalé (remarque obligatoire).',
              style: TextStyle(fontSize: 12, color: Color(0xFF9B1C1C)),
            ),
          ],
          const SizedBox(height: 14),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: StockColors.teal,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: () => _receive(lines),
            icon: const Icon(Icons.check_circle_outline_rounded),
            label: Text(lines.length > 1 ? 'Confirmer la réception (${lines.length})' : 'Confirmer la réception'),
          ),
        ],
      ),
    );
  }

  Widget _productLine(StockTransfer g) {
    final (tag, bg, fg) = _transferTag([g]);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          StockPhoto(fileId: g.photoFileId, fallback: g.categoryIcon, size: 36),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              g.itemName + (g.lotNumber == 'SANS-LOT' ? '' : ' · lot ${g.lotNumber}'),
              style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ),
          Text('${stockQty(g.quantity)} ${g.unit}', style: const TextStyle(fontWeight: FontWeight.w800)),
          const SizedBox(width: 6),
          StockTag(tag, background: bg, foreground: fg),
        ],
      ),
    );
  }

  Widget _receivedBlock(StockTransfer t, {bool named = false}) {
    final fmt = DateFormat("dd/MM/yyyy 'à' HH:mm");
    final gap = t.gap > 0;
    return _box(
      color: gap ? const Color(0xFFFBE9E9) : StockColors.okTint,
      border: gap ? const Color(0xFFF0C4C4) : const Color(0xFFBFD8C5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            named
                ? '${t.itemName} : ${gap ? 'reçu avec un écart de ${stockQty(t.gap)} ${t.unit}' : (t.toStore ? 'entré dans le stock du magasin' : 'reçu au bâtiment')}'
                : (gap
                      ? 'Reçu avec un écart de ${stockQty(t.gap)} ${t.unit}'
                      : (t.toStore ? 'Entré dans le stock du magasin' : 'Reçu au bâtiment')),
            style: TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 15,
              color: gap ? const Color(0xFF9B1C1C) : StockColors.ok,
            ),
          ),
          const SizedBox(height: 8),
          _line('Reçu', '${stockQty(t.receivedQuantity ?? 0)} ${t.unit}'),
          _line('État', stockArrivalStates[t.receivedState] ?? t.receivedState ?? '?'),
          _line('Par', '${t.receivedBy ?? '?'}${t.receivedAt == null ? '' : ' le ${fmt.format(t.receivedAt!)}'}'),
          if (t.receivedNote != null) _line('Remarque', t.receivedNote!),
        ],
      ),
    );
  }
}
