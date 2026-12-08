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

/// Demande de livraison vers un bâtiment : bâtiment, un ou PLUSIEURS articles avec leur quantité,
/// remarque. Rien ne sort encore du stock : chaque article devient une demande « À PRÉVALIDER »
/// (puis prévalidée → l'expéditeur choisit le lot et le chauffeur et valide l'expédition).
/// Renvoie (pop) les livraisons créées.
class StockDeliveryFormScreen extends StatefulWidget {
  final String? initialFarmId; // bâtiment déjà choisi (ex. celui du compte)
  final bool lockFarm; // le compte ne demande que pour son bâtiment

  const StockDeliveryFormScreen({super.key, this.initialFarmId, this.lockFarm = false});

  @override
  State<StockDeliveryFormScreen> createState() => _StockDeliveryFormScreenState();
}

class _ReqLine {
  final StockItem item;
  final TextEditingController qty = TextEditingController();

  _ReqLine(this.item);

  double? get quantity => double.tryParse(qty.text.trim().replaceAll(',', '.'));

  String? get problem {
    if (qty.text.trim().isEmpty) return 'Quantité ?';
    final q = quantity;
    return q == null || q <= 0 ? 'Quantité invalide' : null;
  }
}

class _StockDeliveryFormScreenState extends State<StockDeliveryFormScreen> {
  final _api = StockService.instance;
  final _note = TextEditingController();
  final List<_ReqLine> _lines = [];
  List<Farm>? _farms;
  List<StockItem> _items = [];
  late String? _farmId = widget.initialFarmId;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _note.dispose();
    for (final l in _lines) {
      l.qty.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([MongoService().getFarms(), _api.items()]);
      if (!mounted) return;
      setState(() {
        // Compte rattaché à des bâtiments : il ne voit et ne demande que pour ceux-là.
        _farms = PermissionService.instance.visibleFarms(
          (r[0] as List<Farm>).where((f) => f.id != null).toList(),
          (f) => f.id,
        )..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        if (_farmId != null && !_farms!.any((f) => f.id == _farmId)) _farmId = null;
        if (_farms!.length == 1 && PermissionService.instance.attachedFarmIds != null) _farmId = _farms!.first.id;
        _items = (r[1] as List<StockItem>).where((i) => i.isActive).toList()
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _addItems() async {
    final picked = await showStockMultiPicker<StockItem>(
      context,
      title: 'Articles demandés',
      items: _items,
      keyOf: (i) => i.id,
      labelOf: (i) => i.name,
      subtitleOf: (i) => i.categoryName ?? '',
      trailingOf: PermissionService.instance.canSeeStockQty ? (i) => 'stock ${stockQty(i.stock)} ${i.unit}' : null,
      photoOf: (i) => i.photoFileId,
      iconOf: (i) => i.categoryIcon ?? '📦',
      already: {for (final l in _lines) l.item.id},
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    setState(() => _lines.addAll(picked.map(_ReqLine.new)));
  }

  void _remove(int i) => setState(() => _lines.removeAt(i).qty.dispose());

  bool get _ready => _farmId != null && _lines.isNotEmpty && _lines.every((l) => l.problem == null);

  Future<void> _submit() async {
    if (!_ready) return;
    final farm = _farms!.firstWhere((f) => f.id == _farmId).name;
    // Seul l'admin voit le stock : pour les autres, on demande librement, tout se joue à la validation.
    final short = PermissionService.instance.canSeeStockQty
        ? _lines.where((l) => l.quantity! > l.item.stock).toList()
        : <_ReqLine>[];
    final ok = await stockConfirm(
      context,
      title: _lines.length > 1 ? 'Demander ces ${_lines.length} articles ?' : 'Demander cette livraison ?',
      lines: [
        'Êtes-vous sûr de vouloir demander pour le bâtiment $farm :',
        for (final l in _lines) '• ${stockQty(l.quantity!)} ${l.item.unit} de ${l.item.name}',
        for (final l in short)
          'Attention : il n\'y a que ${stockQty(l.item.stock)} ${l.item.unit} de ${l.item.name} en stock.',
        'La demande doit d\'abord être prévalidée. Rien ne sort du stock avant la validation de l\'expédition.',
      ],
      confirm: 'Oui, demander',
    );
    if (!ok || !mounted) return;
    try {
      final created = await runBlocking(
        context,
        () => _api.createDeliveries(
          farmId: _farmId!,
          lines: [for (final l in _lines) (itemId: l.item.id, quantity: l.quantity!)],
          note: _note.text.trim().isEmpty ? null : _note.text.trim(),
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
            Text('Demande de matériel', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            Text('Vers un bâtiment · expédiée ensuite', style: TextStyle(fontSize: 12, color: StockColors.muted)),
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
                DropdownButtonFormField<String>(
                  initialValue: _farmId,
                  isExpanded: true,
                  decoration: stockInput('Bâtiment de destination'),
                  items: [for (final f in farms) DropdownMenuItem(value: f.id!, child: Text(f.name))],
                  onChanged: widget.lockFarm || (farms.length == 1 && _farmId == farms.first.id)
                      ? null
                      : (v) => setState(() => _farmId = v),
                ),
                const SizedBox(height: 18),
                Text(
                  'ARTICLES DEMANDÉS (${_lines.length})',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: .6,
                    color: StockColors.muted,
                  ),
                ),
                const SizedBox(height: 8),
                for (var i = 0; i < _lines.length; i++) _lineCard(i),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: StockColors.teal,
                    side: const BorderSide(color: StockColors.teal),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _items.isEmpty ? null : _addItems,
                  icon: const Icon(Icons.playlist_add_rounded),
                  label: Text(_lines.isEmpty ? 'Choisir les articles' : 'Ajouter d\'autres articles'),
                ),
                const SizedBox(height: 14),
                TextField(controller: _note, maxLines: 2, decoration: stockInput('Remarque (facultatif)')),
                const SizedBox(height: 12),
                const Text(
                  'Chaque article part « À PRÉVALIDER ». Une fois prévalidé (quantité inchangée), l\'expéditeur '
                  'choisit le lot et le chauffeur puis valide l\'expédition : c\'est seulement à ce moment que '
                  'la quantité sort du stock et que la livraison part en route.',
                  style: TextStyle(fontSize: 12, color: StockColors.muted, height: 1.35),
                ),
                const SizedBox(height: 16),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: StockColors.teal,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _ready ? _submit : null,
                  icon: const Icon(Icons.outbox_rounded),
                  label: Text(
                    _lines.length > 1 ? 'Envoyer la demande (${_lines.length} articles)' : 'Envoyer la demande',
                  ),
                ),
              ],
            ),
    );
  }

  Widget _lineCard(int n) {
    final l = _lines[n];
    final i = l.item;
    final q = l.quantity;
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
          StockPhoto(fileId: i.photoFileId, fallback: i.categoryIcon ?? '📦', size: 42),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(i.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                if (PermissionService.instance.canSeeStockQty)
                  Text(
                    'Stock : ${stockQty(i.stock)} ${i.unit}',
                    style: TextStyle(
                      fontSize: 12,
                      color: q != null && q > i.stock ? StockColors.warn : StockColors.muted,
                    ),
                  )
                else if (i.categoryName != null)
                  Text(i.categoryName!, style: const TextStyle(fontSize: 12, color: StockColors.muted)),
              ],
            ),
          ),
          SizedBox(
            width: 110,
            child: TextField(
              controller: l.qty,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              onChanged: (_) => setState(() {}),
              decoration: stockInput(
                'Quantité',
                suffix: i.unit,
              ).copyWith(isDense: true, errorText: l.qty.text.trim().isEmpty ? null : l.problem),
            ),
          ),
          IconButton(
            tooltip: 'Retirer',
            icon: const Icon(Icons.close_rounded, size: 20, color: StockColors.muted),
            onPressed: () => _remove(n),
          ),
        ],
      ),
    );
  }
}

/// Choix du lot d'où sort une livraison : le lot qui périme le plus tôt est signalé
/// « proposé » ; un lot « à vérifier » (frigo sorti de sa plage) ne peut pas sortir.
class StockLotChooser extends StatelessWidget {
  final List<StockLotPlace> lots;
  final String? selectedLotId;
  final String unit;
  final ValueChanged<StockLotPlace> onSelect;

  const StockLotChooser({
    super.key,
    required this.lots,
    required this.selectedLotId,
    required this.unit,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    if (lots.isEmpty) {
      return const Text('Plus aucun lot en stock pour cet article.', style: TextStyle(color: StockColors.muted));
    }
    final firstOk = lots.where((l) => !l.toCheck).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (final l in lots) _lotTile(l, suggested: identical(l, firstOk))],
    );
  }

  Widget _lotTile(StockLotPlace l, {required bool suggested}) {
    final selected = selectedLotId == l.lotId;
    final exp = l.expiryDate == null ? null : DateTime.tryParse(l.expiryDate!);
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: l.toCheck
            ? const Color(0xFFF3F3F1)
            : selected
            ? StockColors.tealTint
            : Colors.white,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: l.toCheck ? null : () => onSelect(l),
          child: Container(
            padding: const EdgeInsets.fromLTRB(4, 6, 12, 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: selected ? StockColors.teal : StockColors.border),
            ),
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  child: Icon(
                    selected ? Icons.radio_button_checked_rounded : Icons.radio_button_off_rounded,
                    color: l.toCheck
                        ? StockColors.border
                        : selected
                        ? StockColors.teal
                        : StockColors.muted,
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l.lotNumber == 'SANS-LOT' ? 'Sans n° de lot' : 'Lot ${l.lotNumber}',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: l.toCheck ? StockColors.muted : StockColors.ink,
                        ),
                      ),
                      Text(
                        [
                          '${l.inFridge ? '❄' : '🏬'} ${l.locationName}',
                          if (exp != null) 'exp. ${DateFormat('MM/yyyy').format(exp)}',
                        ].join(' · '),
                        style: const TextStyle(fontSize: 12, color: StockColors.muted),
                      ),
                      if (l.toCheck)
                        const Text(
                          'À vérifier : ne peut pas sortir avant confirmation (écran du frigo)',
                          style: TextStyle(fontSize: 11.5, color: StockColors.warn, fontWeight: FontWeight.w700),
                        )
                      else if (suggested)
                        const Text(
                          'Proposé : périme le plus tôt',
                          style: TextStyle(fontSize: 11.5, color: StockColors.tealDark, fontWeight: FontWeight.w700),
                        ),
                    ],
                  ),
                ),
                Text('${stockQty(l.quantity)} $unit', style: const TextStyle(fontWeight: FontWeight.w800)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Message après l'envoi d'une demande (un ou plusieurs articles).
String stockRequestSentText(List<StockDelivery> created) => created.length == 1
    ? 'Demande ${created.first.number} envoyée pour ${created.first.farmName} : en attente de prévalidation'
    : '${created.length} demandes envoyées (${created.first.number} … ${created.last.number}) pour '
          '${created.first.farmName} : en attente de prévalidation';
