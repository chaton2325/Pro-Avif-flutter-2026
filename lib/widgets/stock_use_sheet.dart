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

/// Un matériel (un lot) dans un bâtiment : EN STOCK (non ouvert) → « Mettre en utilisation » →
/// EN UTILISATION → « Terminé » (sort du bâtiment). Aussi « Utiliser directement » (consommé d'un
/// coup) et « Tout est utilisé ». Chaque action passe par une confirmation. Renvoie true si le
/// stock du bâtiment a changé.
Future<bool> showStockUseSheet(BuildContext context, StockSiteItem item) async =>
    await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: StockColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => _UseSheet(item: item),
    ) ==
    true;

/// « 3 en stock · 1 en utilisation » (orange), sous un matériel d'un bâtiment.
Widget stockInUseText(double sealed, double inUse, String unit) => Text.rich(
  TextSpan(
    children: [
      TextSpan(text: '${stockQty(sealed)} en stock · '),
      TextSpan(
        text: '${stockQty(inUse)} en utilisation',
        style: const TextStyle(color: Color(0xFF9A5B00), fontWeight: FontWeight.w800),
      ),
    ],
  ),
  style: const TextStyle(fontSize: 12, color: StockColors.muted),
);

/// Plusieurs lots du même matériel dans un bâtiment : on choisit d'abord le lot.
Future<bool> showStockUseForLots(BuildContext context, List<StockSiteItem> all) async {
  final lots = all.where((l) => l.usable).toList();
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
                subtitle: l.inUse > 0 ? Text('dont ${stockQty(l.inUse)} en utilisation') : null,
                trailing: Text(
                  '${stockQty(l.total)} ${l.unit}',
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

/// Les actions possibles sur un matériel d'un bâtiment.
enum _Act { open, finish, use, all }

class _UseSheetState extends State<_UseSheet> {
  late final _qty = TextEditingController(text: '1');
  final _note = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _qty.dispose();
    _note.dispose();
    super.dispose();
  }

  StockSiteItem get _i => widget.item;

  double get _max => _i.quantity > _i.inUse ? _i.quantity : _i.inUse;

  double get _v => double.tryParse(_qty.text.trim().replaceAll(',', '.')) ?? 0;

  void _set(double v) => setState(() {
    _qty.text = stockQty(v < 0 ? 0 : (v > _max ? _max : v));
    _error = null;
  });

  Future<void> _do(_Act act) async {
    final i = _i;
    final q = act == _Act.all ? i.total : _v;
    final limit = act == _Act.finish ? i.inUse : (act == _Act.all ? i.total : i.quantity);
    if (q <= 0) {
      setState(() => _error = 'Indiquez combien');
      return;
    }
    if (q > limit + 1e-9) {
      setState(
        () => _error = act == _Act.finish
            ? 'Il n\'y en a que ${stockQty(i.inUse)} ${i.unit} en utilisation'
            : 'Il n\'y en a que ${stockQty(i.quantity)} ${i.unit} en stock (non ouvert)',
      );
      return;
    }
    final what = '${stockQty(q)} ${i.unit} de ${i.itemName}';
    final (title, question, confirm, after) = switch (act) {
      _Act.open => (
        'Mettre en utilisation ?',
        'Êtes-vous sûr de vouloir mettre $what en utilisation à ${i.farmName} ?',
        'Oui, mettre en utilisation',
        'Ensuite : ${stockQty(i.quantity - q)} en stock · ${stockQty(i.inUse + q)} en utilisation.',
      ),
      _Act.finish => (
        'C\'est terminé ?',
        'Êtes-vous sûr que $what en utilisation est terminé (fini) à ${i.farmName} ?',
        'Oui, terminé',
        'Il restera ${stockQty(i.total - q)} ${i.unit} dans le bâtiment.',
      ),
      _Act.use => (
        'Utiliser directement ?',
        'Êtes-vous sûr de vouloir déclarer $what utilisé(s) directement à ${i.farmName} ?',
        'Oui, déclarer',
        'Il restera ${stockQty(i.total - q)} ${i.unit} dans le bâtiment.',
      ),
      _Act.all => (
        'Tout est utilisé ?',
        'Êtes-vous sûr que tout le ${i.itemName} de ${i.farmName} est utilisé ($what) ?',
        'Oui, tout est utilisé',
        'Il ne restera plus rien de ce lot dans le bâtiment.',
      ),
    };
    final ok = await stockConfirm(
      context,
      title: title,
      lines: [question, if (!i.noLot) 'Lot ${i.lotNumber}', after],
      confirm: confirm,
      danger: act == _Act.all,
    );
    if (!ok || !mounted) return;
    final api = StockService.instance;
    final note = _note.text.trim().isEmpty ? null : _note.text.trim();
    try {
      await runBlocking(context, () async {
        switch (act) {
          case _Act.open:
            await api.openOnSite(i.farmId, itemId: i.itemId, lotNumber: i.lotNumber, quantity: q, note: note);
          case _Act.finish:
            await api.finishOnSite(i.farmId, itemId: i.itemId, lotNumber: i.lotNumber, quantity: q, note: note);
          case _Act.use:
            await api.useOnSite(i.farmId, itemId: i.itemId, lotNumber: i.lotNumber, quantity: q, note: note);
          case _Act.all:
            await api.useOnSite(i.farmId, itemId: i.itemId, lotNumber: i.lotNumber, all: true, note: note);
        }
      });
      if (!mounted) return;
      stockSnack(context, switch (act) {
        _Act.open => '$what mis en utilisation',
        _Act.finish => '$what terminé(s)',
        _Act.use => '$what utilisé(s)',
        _Act.all => 'Tout le ${i.itemName} est utilisé',
      }, ok: true);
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

  Widget _count(String label, double n, Color bg, Color fg, IconData icon) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
      child: Column(
        children: [
          Icon(icon, color: fg, size: 20),
          const SizedBox(height: 2),
          Text(
            '${stockQty(n)} ${_i.unit}',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900, color: fg),
          ),
          Text(
            label,
            style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg),
          ),
        ],
      ),
    ),
  );

  Widget _action({
    required _Act act,
    required IconData icon,
    required String label,
    required String help,
    required bool enabled,
    bool primary = false,
  }) {
    final color = act == _Act.all ? const Color(0xFF9B1C1C) : StockColors.tealDark;
    final child = Row(
      children: [
        Icon(icon, size: 22),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5)),
              Text(
                help,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  color: primary ? Colors.white70 : StockColors.muted,
                ),
              ),
            ],
          ),
        ),
      ],
    );
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
    const pad = EdgeInsets.symmetric(horizontal: 14, vertical: 12);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: primary
          ? FilledButton(
              style: FilledButton.styleFrom(backgroundColor: StockColors.teal, padding: pad, shape: shape),
              onPressed: enabled ? () => _do(act) : null,
              child: child,
            )
          : OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: color,
                side: BorderSide(color: enabled ? color : StockColors.border),
                padding: pad,
                shape: shape,
              ),
              onPressed: enabled ? () => _do(act) : null,
              child: child,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final i = _i;
    final v = _v;
    final n = '${stockQty(v)} ${i.unit}';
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
            Row(
              children: [
                _count('en stock', i.quantity, StockColors.tealTint, StockColors.tealDark, Icons.inventory_2_outlined),
                const SizedBox(width: 8),
                _count(
                  'en utilisation',
                  i.inUse,
                  const Color(0xFFFFF4E0),
                  const Color(0xFF9A5B00),
                  Icons.hourglass_bottom_rounded,
                ),
              ],
            ),
            const SizedBox(height: 16),
            const Text('Combien ?', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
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
                    decoration: stockInput('').copyWith(labelText: '', isDense: true),
                  ),
                ),
                // L'unité à côté du champ, pas dedans : elle cachait le chiffre saisi.
                const SizedBox(width: 8),
                Text(
                  i.unit,
                  style: const TextStyle(fontWeight: FontWeight.w700, color: StockColors.muted),
                ),
                const SizedBox(width: 12),
                _round(Icons.add_rounded, v < _max ? () => _set(v + 1) : null),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _note,
              decoration: stockInput('Remarque (facultatif)', hint: 'ex. lavage des mangeoires'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(
                _error!,
                style: const TextStyle(color: Color(0xFF9B1C1C), fontWeight: FontWeight.w700),
              ),
            ],
            const SizedBox(height: 8),
            if (!i.consumable)
              Padding(
                padding: const EdgeInsets.only(top: 4, bottom: 4),
                child: Text(
                  '${i.itemName} est non consommable : il ne s\'utilise pas. Il part par un transfert ou un '
                  'retour au magasin. Vous pouvez seulement terminer ce qui était en utilisation.',
                  style: const TextStyle(fontSize: 12.5, color: StockColors.muted, height: 1.35),
                ),
              ),
            if (i.consumable)
              _action(
                act: _Act.open,
                icon: Icons.play_arrow_rounded,
                label: 'Mettre en utilisation ($n)',
                help: 'On l\'ouvre et on s\'en sert petit à petit (ex. un savon). Il reste compté ici.',
                enabled: i.quantity > 0 && v > 0 && v <= i.quantity,
                primary: true,
              ),
            _action(
              act: _Act.finish,
              icon: Icons.check_circle_outline_rounded,
              label: 'Terminé ($n)',
              help: 'Ce qui était en utilisation est fini : il sort du bâtiment.',
              enabled: i.inUse > 0 && v > 0 && v <= i.inUse,
            ),
            if (i.consumable)
              _action(
                act: _Act.use,
                icon: Icons.bolt_rounded,
                label: 'Utiliser directement ($n)',
                help: 'Consommé d\'un coup (une dose, un sachet) : sort tout de suite.',
                enabled: i.quantity > 0 && v > 0 && v <= i.quantity,
              ),
            if (i.consumable)
              _action(
                act: _Act.all,
                icon: Icons.done_all_rounded,
                label: 'Tout est utilisé (${stockQty(i.total)} ${i.unit})',
                help: 'Tout ce lot, en stock et en utilisation, sort du bâtiment.',
                enabled: i.total > 0,
              ),
          ],
        ),
      ),
    );
  }
}
