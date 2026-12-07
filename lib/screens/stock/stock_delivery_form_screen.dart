import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/farm.dart';
import '../../models/stock.dart';
import '../../services/mongo_service.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/blocking_loader.dart';
import '../../widgets/stock_widgets.dart';

/// Demande de livraison vers un bâtiment : bâtiment, article, quantité, remarque. Rien ne sort
/// encore du stock : la livraison attend « À EXPÉDIER » que l'expéditeur choisisse le lot et le
/// chauffeur et la fasse partir (écran de détail de la livraison).
class StockDeliveryFormScreen extends StatefulWidget {
  final String? initialFarmId; // bâtiment déjà choisi (ex. celui du compte)
  final bool lockFarm; // le compte ne demande que pour son bâtiment

  const StockDeliveryFormScreen({super.key, this.initialFarmId, this.lockFarm = false});

  @override
  State<StockDeliveryFormScreen> createState() => _StockDeliveryFormScreenState();
}

class _StockDeliveryFormScreenState extends State<StockDeliveryFormScreen> {
  final _api = StockService.instance;
  final _qty = TextEditingController();
  final _note = TextEditingController();
  List<Farm>? _farms;
  List<StockItem> _items = [];
  late String? _farmId = widget.initialFarmId;
  StockItem? _item;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _qty.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([MongoService().getFarms(), _api.items()]);
      if (!mounted) return;
      setState(() {
        _farms = (r[0] as List<Farm>).where((f) => f.id != null).toList()
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        _items = (r[1] as List<StockItem>).where((i) => i.isActive).toList()
          ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _pickItem() async {
    final picked = await showModalBottomSheet<StockItem>(
      context: context,
      isScrollControlled: true,
      backgroundColor: StockColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => _ItemPicker(items: _items),
    );
    if (picked == null || !mounted) return;
    setState(() => _item = picked);
  }

  double? get _quantity => double.tryParse(_qty.text.trim().replaceAll(',', '.'));

  String? get _qtyProblem {
    if (_qty.text.trim().isEmpty) return null;
    final q = _quantity;
    if (q == null || q <= 0) return 'Quantité invalide';
    return null;
  }

  bool get _ready => _farmId != null && _item != null && _quantity != null && _qtyProblem == null;

  Future<void> _submit() async {
    if (!_ready) return;
    final item = _item!;
    final q = _quantity!;
    final farm = _farms!.firstWhere((f) => f.id == _farmId).name;
    final ok = await stockConfirm(
      context,
      title: 'Demander cette livraison ?',
      lines: [
        'Êtes-vous sûr de vouloir demander la livraison de ${stockQty(q)} ${item.unit} de ${item.name} '
            'au bâtiment $farm ?',
        if (q > item.stock) 'Attention : il n\'y a que ${stockQty(item.stock)} ${item.unit} en stock aujourd\'hui.',
        'Rien ne sort du stock maintenant : l\'expéditeur choisira le lot et le chauffeur.',
      ],
      confirm: 'Oui, demander',
    );
    if (!ok || !mounted) return;
    try {
      final d = await runBlocking(
        context,
        () => _api.createDelivery(
          farmId: _farmId!,
          itemId: item.id,
          quantity: q,
          note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        ),
      );
      if (mounted) Navigator.pop(context, d);
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final farms = _farms;
    final item = _item;
    return Scaffold(
      backgroundColor: StockColors.surface,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        foregroundColor: StockColors.ink,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Demande de livraison', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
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
                  onChanged: widget.lockFarm ? null : (v) => setState(() => _farmId = v),
                ),
                const SizedBox(height: 14),
                _itemField(),
                if (item != null) ...[
                  const SizedBox(height: 14),
                  TextField(
                    controller: _qty,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() {}),
                    decoration: stockInput(
                      'Quantité demandée',
                      suffix: item.unit,
                      helper: 'En stock : ${stockQty(item.stock)} ${item.unit}',
                    ).copyWith(errorText: _qtyProblem),
                  ),
                ],
                const SizedBox(height: 14),
                TextField(controller: _note, maxLines: 2, decoration: stockInput('Remarque (facultatif)')),
                const SizedBox(height: 12),
                const Text(
                  'La demande part « À EXPÉDIER ». L\'expéditeur choisit le lot et le chauffeur : '
                  'c\'est à ce moment que la quantité sort du stock et que la livraison part en route.',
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
                  label: const Text('Envoyer la demande'),
                ),
              ],
            ),
    );
  }

  Widget _itemField() {
    final i = _item;
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: _pickItem,
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: StockColors.border),
          ),
          child: Row(
            children: [
              if (i == null)
                const Padding(
                  padding: EdgeInsets.all(6),
                  child: Icon(Icons.inventory_2_outlined, color: StockColors.muted),
                )
              else
                StockPhoto(fileId: i.photoFileId, fallback: i.categoryIcon ?? '📦', size: 44),
              const SizedBox(width: 10),
              Expanded(
                child: i == null
                    ? const Text('Choisir l\'article', style: TextStyle(color: StockColors.muted))
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(i.name, style: const TextStyle(fontWeight: FontWeight.w800)),
                          Text(
                            'Stock : ${stockQty(i.stock)} ${i.unit}',
                            style: const TextStyle(fontSize: 12, color: StockColors.muted),
                          ),
                        ],
                      ),
              ),
              const Icon(Icons.expand_more_rounded, color: StockColors.muted),
            ],
          ),
        ),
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

/// Choix de l'article demandé, avec recherche.
class _ItemPicker extends StatefulWidget {
  final List<StockItem> items;

  const _ItemPicker({required this.items});

  @override
  State<_ItemPicker> createState() => _ItemPickerState();
}

class _ItemPickerState extends State<_ItemPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.toLowerCase();
    final items = widget.items.where((i) => q.isEmpty || i.name.toLowerCase().contains(q)).toList();
    return SizedBox(
      height: MediaQuery.of(context).size.height * .75,
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Article demandé', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 10),
            TextField(
              autofocus: true,
              onChanged: (v) => setState(() => _q = v.trim()),
              decoration: stockInput(
                'Rechercher',
              ).copyWith(prefixIcon: const Icon(Icons.search_rounded), isDense: true),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: items.isEmpty
                  ? const Center(
                      child: Text('Aucun article.', style: TextStyle(color: StockColors.muted)),
                    )
                  : ListView(
                      children: [
                        for (final i in items)
                          ListTile(
                            contentPadding: const EdgeInsets.symmetric(horizontal: 4),
                            leading: StockPhoto(fileId: i.photoFileId, fallback: i.categoryIcon ?? '📦', size: 40),
                            title: Text(i.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: Text('${i.categoryName ?? ''} · ${i.locations.join(', ')}'),
                            trailing: Text(
                              '${stockQty(i.stock)} ${i.unit}',
                              style: const TextStyle(fontWeight: FontWeight.w800),
                            ),
                            onTap: () => Navigator.pop(context, i),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
