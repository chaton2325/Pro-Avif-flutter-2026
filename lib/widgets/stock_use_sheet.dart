import 'package:flutter/material.dart';
import '../models/stock.dart';
import '../services/permission_service.dart';
import '../services/stock_service.dart';
import '../utils/stock_colors.dart';
import 'blocking_loader.dart';
import 'stock_widgets.dart';

/// Peut déclarer l'utilisation du matériel dans un bâtiment (stock.utiliser) ?
bool stockCanUse({bool isAdmin = false}) =>
    isAdmin || PermissionService.instance.isAdmin || PermissionService.instance.can('stock.utiliser');

/// Déclarer l'utilisation d'un matériel (un lot) dans un bâtiment : « Utiliser N » (par unité,
/// 1 par défaut) ou « Tout utilisé ». Chaque action passe par une confirmation. Renvoie true si
/// le stock du bâtiment a changé.
Future<bool> showStockUseSheet(BuildContext context, StockSiteItem item) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: StockColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => _UseSheet(item: item),
    ) ==
    true;

/// Plusieurs lots du même matériel dans un bâtiment : on choisit d'abord le lot.
Future<bool> showStockUseForLots(BuildContext context, List<StockSiteItem> lots) async {
  if (lots.isEmpty) return false;
  if (lots.length == 1) return showStockUseSheet(context, lots.first);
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
            'Quel lot de ${lots.first.itemName} ?',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          for (final l in lots)
            Card(
              elevation: 0,
              color: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
                side: const BorderSide(color: StockColors.border),
              ),
              child: ListTile(
                title: Text(
                  l.noLot ? 'Sans n° de lot' : 'Lot ${l.lotNumber}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                trailing: Text(
                  '${stockQty(l.quantity)} ${l.unit}',
                  style: const TextStyle(fontWeight: FontWeight.w800, color: StockColors.tealDark),
                ),
                onTap: () => Navigator.pop(ctx, l),
              ),
            ),
        ],
      ),
    ),
  );
  if (lot == null || !context.mounted) return false;
  return showStockUseSheet(context, lot);
}

class _UseSheet extends StatefulWidget {
  final StockSiteItem item;

  const _UseSheet({required this.item});

  @override
  State<_UseSheet> createState() => _UseSheetState();
}

class _UseSheetState extends State<_UseSheet> {
  late final _qty = TextEditingController(text: widget.item.quantity >= 1 ? '1' : stockQty(widget.item.quantity));
  final _note = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _qty.dispose();
    _note.dispose();
    super.dispose();
  }

  double? get _value => double.tryParse(_qty.text.trim().replaceAll(',', '.'));

  void _set(double v) {
    final max = widget.item.quantity;
    setState(() {
      _qty.text = stockQty(v < 0 ? 0 : (v > max ? max : v));
      _error = null;
    });
  }

  Future<void> _use({required bool all}) async {
    final i = widget.item;
    final q = all ? i.quantity : _value;
    if (q == null || q <= 0) {
      setState(() => _error = 'Indiquez combien vous en avez utilisé');
      return;
    }
    if (q > i.quantity) {
      setState(() => _error = 'Il n\'y en a que ${stockQty(i.quantity)} ${i.unit} ici');
      return;
    }
    final left = i.quantity - q;
    final ok = await stockConfirm(
      context,
      title: all ? 'Tout est utilisé ?' : 'Déclarer cette utilisation ?',
      lines: [
        'Êtes-vous sûr de vouloir déclarer ${stockQty(q)} ${i.unit} de ${i.itemName} utilisé(s) à ${i.farmName} ?',
        if (!i.noLot) 'Lot ${i.lotNumber}',
        'Il restera ${stockQty(left)} ${i.unit} dans le bâtiment.',
      ],
      confirm: all ? 'Oui, tout est utilisé' : 'Oui, déclarer',
      danger: all,
    );
    if (!ok || !mounted) return;
    try {
      await runBlocking(
        context,
        () => StockService.instance.useOnSite(
          i.farmId,
          itemId: i.itemId,
          lotNumber: i.lotNumber,
          quantity: all ? null : q,
          all: all,
          note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        ),
      );
      if (!mounted) return;
      stockSnack(context, '${stockQty(q)} ${i.unit} de ${i.itemName} utilisé(s) · reste ${stockQty(left)}', ok: true);
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Widget _round(IconData icon, VoidCallback? onTap) => Material(
    color: onTap == null ? const Color(0xFFF0F2EF) : StockColors.tealTint,
    shape: const CircleBorder(),
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Icon(icon, color: onTap == null ? StockColors.muted : StockColors.tealDark),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final i = widget.item;
    final v = _value ?? 0;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                StockPhoto(fileId: i.photoFileId, fallback: i.categoryIcon, size: 52),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(i.itemName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                      Text(
                        '🏠 ${i.farmName}${i.noLot ? '' : ' · lot ${i.lotNumber}'}',
                        style: const TextStyle(color: StockColors.muted),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: StockColors.tealTint, borderRadius: BorderRadius.circular(12)),
              child: Text(
                'Il y en a ${stockQty(i.quantity)} ${i.unit} dans ce bâtiment.',
                style: const TextStyle(fontWeight: FontWeight.w800, color: StockColors.tealDark),
              ),
            ),
            const SizedBox(height: 16),
            const Text('Combien en avez-vous utilisé ?', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _round(Icons.remove_rounded, v > 1 ? () => _set(v - 1) : null),
                const SizedBox(width: 12),
                SizedBox(
                  width: 110,
                  child: TextField(
                    controller: _qty,
                    textAlign: TextAlign.center,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    onChanged: (_) => setState(() => _error = null),
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900, color: StockColors.tealDark),
                    decoration: stockInput('', suffix: i.unit).copyWith(labelText: '', isDense: true),
                  ),
                ),
                const SizedBox(width: 12),
                _round(Icons.add_rounded, v < i.quantity ? () => _set(v + 1) : null),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              decoration: stockInput('Pour quoi ? (facultatif)', hint: 'ex. lavage des mangeoires'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: const TextStyle(color: Color(0xFF9B1C1C), fontWeight: FontWeight.w700),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: StockColors.teal,
                minimumSize: const Size.fromHeight(52),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () => _use(all: false),
              icon: const Icon(Icons.check_rounded),
              label: Text(
                'Utiliser ${stockQty(v)} ${i.unit}',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFF9B1C1C),
                side: const BorderSide(color: Color(0xFF9B1C1C)),
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: () => _use(all: true),
              icon: const Icon(Icons.done_all_rounded),
              label: Text(
                'Tout est utilisé (${stockQty(i.quantity)} ${i.unit})',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
