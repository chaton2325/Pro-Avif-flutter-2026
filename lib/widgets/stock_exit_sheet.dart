import 'package:flutter/material.dart';
import '../models/stock.dart';
import '../services/permission_service.dart';
import '../services/stock_service.dart';
import '../utils/stock_colors.dart';
import 'blocking_loader.dart';
import 'stock_widgets.dart';

/// Peut sortir du matériel du stock d'un bâtiment (stock.sortir) ?
bool stockCanExit({bool isAdmin = false}) =>
    isAdmin || PermissionService.instance.isAdmin || PermissionService.instance.can('stock.sortir');

/// Raisons d'une sortie (mêmes clés que le serveur).
const stockExitReasons = {
  'casse': ('Cassé / abîmé', Icons.broken_image_outlined),
  'perime': ('Périmé', Icons.event_busy_outlined),
  'perdu': ('Perdu / volé', Icons.search_off_rounded),
  'donne': ('Donné / prêté', Icons.volunteer_activism_outlined),
  'autre': ('Autre', Icons.more_horiz_rounded),
};

/// SORTIR DU STOCK un matériel (un lot) d'un bâtiment : combien, d'où (en stock / en
/// utilisation) et pourquoi (cassé, périmé…). « Autre » demande une explication. Confirmation
/// puis enregistrement. Renvoie true si le stock du bâtiment a changé.
Future<bool> showStockExitSheet(BuildContext context, StockSiteItem item) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: StockColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => _ExitSheet(item: item),
    ) ==
    true;

/// Plusieurs lots du même matériel : on choisit d'abord le lot.
Future<bool> showStockExitForLots(BuildContext context, List<StockSiteItem> all) async {
  final lots = all.where((l) => l.total > 0).toList();
  if (lots.isEmpty) return false;
  if (lots.length == 1) return showStockExitSheet(context, lots.first);
  final lot = await showModalBottomSheet<StockSiteItem>(
    context: context,
    backgroundColor: StockColors.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (ctx) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
        children: [
          Text(
            'Sortir quel lot de ${lots.first.itemName} ?',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          for (final l in lots)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(l.lotNumber == 'SANS-LOT' ? 'Sans lot' : 'Lot ${l.lotNumber}'),
              subtitle: Text('${stockQty(l.quantity)} en stock · ${stockQty(l.inUse)} en utilisation'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.pop(ctx, l),
            ),
        ],
      ),
    ),
  );
  if (lot == null || !context.mounted) return false;
  return showStockExitSheet(context, lot);
}

class _ExitSheet extends StatefulWidget {
  final StockSiteItem item;

  const _ExitSheet({required this.item});

  @override
  State<_ExitSheet> createState() => _ExitSheetState();
}

class _ExitSheetState extends State<_ExitSheet> {
  static const _red = Color(0xFF9B1C1C);
  final _qty = TextEditingController(text: '1');
  final _note = TextEditingController();
  late String _source = widget.item.quantity > 0 ? 'stock' : 'inUse';
  String? _reason;
  String? _error;

  @override
  void dispose() {
    _qty.dispose();
    _note.dispose();
    super.dispose();
  }

  StockSiteItem get i => widget.item;
  double get _max => _source == 'stock' ? i.quantity : i.inUse;
  double get _value => double.tryParse(_qty.text.trim().replaceAll(',', '.')) ?? 0;

  void _set(double v) => setState(() {
    _qty.text = stockQty(v < 1 ? 1 : (v > _max ? _max : v));
    _error = null;
  });

  Future<void> _go() async {
    final v = _value;
    if (v <= 0) return setState(() => _error = 'Indiquez combien sortent');
    if (v > _max + 1e-9) {
      return setState(
        () => _error = 'Pas plus que ${stockQty(_max)} ${i.unit} ${_source == 'stock' ? 'en stock' : 'en utilisation'}',
      );
    }
    if (_reason == null) return setState(() => _error = 'Choisissez la raison de la sortie');
    final note = _note.text.trim();
    if (_reason == 'autre' && note.isEmpty) return setState(() => _error = 'Expliquez la raison dans la remarque');
    final label = stockExitReasons[_reason]!.$1;
    final ok = await stockConfirm(
      context,
      title: 'Sortir du stock ?',
      lines: [
        'Êtes-vous sûr de sortir ${stockQty(v)} ${i.unit} de ${i.itemName} du stock de ${i.farmName} ?',
        'Raison : $label${note.isEmpty ? '' : ' — $note'}',
        if (_source == 'inUse') 'Pris dans ce qui est en utilisation.',
        'Ils ne seront plus comptés dans le bâtiment.',
      ],
      confirm: 'Oui, sortir',
      danger: true,
    );
    if (!ok || !mounted) return;
    try {
      await runBlocking(
        context,
        () => StockService.instance.exitFromSite(
          i.farmId,
          itemId: i.itemId,
          lotNumber: i.lotNumber,
          quantity: v,
          reason: _reason!,
          source: _source,
          note: note.isEmpty ? null : note,
        ),
      );
      if (!mounted) return;
      stockSnack(context, '${stockQty(v)} ${i.unit} de ${i.itemName} sorti(s) : $label', ok: true);
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Widget _round(IconData icon, VoidCallback? onTap) => Material(
    color: onTap == null ? const Color(0xFFF0F2EF) : const Color(0xFFFBE9E9),
    shape: const CircleBorder(),
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Icon(icon, size: 22, color: onTap == null ? StockColors.muted : _red),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final v = _value;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  StockPhoto(fileId: i.photoFileId, fallback: i.categoryIcon, size: 44),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Sortir du stock · ${i.itemName}',
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                        ),
                        Text(
                          '🏠 ${i.farmName}${i.lotNumber == 'SANS-LOT' ? '' : ' · lot ${i.lotNumber}'}',
                          style: const TextStyle(fontSize: 12.5, color: StockColors.muted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              if (i.inUse > 0 && i.quantity > 0) ...[
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(value: 'stock', label: Text('En stock (${stockQty(i.quantity)})')),
                    ButtonSegment(value: 'inUse', label: Text('En utilisation (${stockQty(i.inUse)})')),
                  ],
                  selected: {_source},
                  onSelectionChanged: (s) => setState(() {
                    _source = s.first;
                    if (_value > _max) _qty.text = stockQty(_max);
                    _error = null;
                  }),
                ),
                const SizedBox(height: 12),
              ] else
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    _source == 'stock'
                        ? '${stockQty(i.quantity)} ${i.unit} en stock ici'
                        : '${stockQty(i.inUse)} ${i.unit} en utilisation ici',
                    style: const TextStyle(fontSize: 13, color: StockColors.muted, fontWeight: FontWeight.w600),
                  ),
                ),
              const Text('Combien sortent ?', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
              const SizedBox(height: 8),
              Row(
                children: [
                  _round(Icons.remove_rounded, v > 1 ? () => _set(v - 1) : null),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 90,
                    child: TextField(
                      controller: _qty,
                      textAlign: TextAlign.center,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setState(() => _error = null),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w900),
                      decoration: stockInput('').copyWith(labelText: '', isDense: true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  // L'unité à côté du champ, pas dedans : elle cacherait le chiffre saisi.
                  Text(
                    i.unit,
                    style: const TextStyle(fontWeight: FontWeight.w700, color: StockColors.muted),
                  ),
                  const SizedBox(width: 10),
                  _round(Icons.add_rounded, v + 1 <= _max ? () => _set(v + 1) : null),
                  const Spacer(),
                  TextButton(onPressed: _max > 0 ? () => _set(_max) : null, child: const Text('Tout')),
                ],
              ),
              const SizedBox(height: 14),
              const Text('Pourquoi ?', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final e in stockExitReasons.entries)
                    ChoiceChip(
                      avatar: Icon(e.value.$2, size: 18, color: _reason == e.key ? Colors.white : _red),
                      label: Text(e.value.$1),
                      selected: _reason == e.key,
                      selectedColor: _red,
                      labelStyle: TextStyle(
                        color: _reason == e.key ? Colors.white : Colors.black87,
                        fontWeight: FontWeight.w700,
                      ),
                      showCheckmark: false,
                      onSelected: (_) => setState(() {
                        _reason = e.key;
                        _error = null;
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _note,
                maxLines: 2,
                onChanged: (_) => setState(() => _error = null),
                decoration: stockInput(
                  _reason == 'autre' ? 'Remarque (obligatoire)' : 'Remarque (facultatif)',
                  hint: 'ex. tombé pendant le nettoyage, date dépassée…',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: const TextStyle(color: _red, fontWeight: FontWeight.w700),
                ),
              ],
              const SizedBox(height: 14),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: _red,
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _max > 0 ? _go : null,
                icon: const Icon(Icons.logout_rounded),
                label: Text(
                  'Sortir ${stockQty(v)} ${i.unit} du stock',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
