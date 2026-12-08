import 'package:flutter/material.dart';
import '../../models/stock.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/blocking_loader.dart';
import '../../widgets/stock_widgets.dart';

/// Réceptionner EN UNE FOIS ce qui est arrivé au bâtiment d'une liste des besoins : pour chaque
/// produit, la quantité reçue (l'envoyé est proposé) et son état ; une remarque seulement s'il y
/// a un écart ou un état autre que « Bon ». Un seul bouton, une confirmation, tout ou rien.
/// Renvoie (pop) true si la réception a été enregistrée.
class StockNeedReceiveScreen extends StatefulWidget {
  final String needNumber;
  final List<StockDelivery> items; // livraisons EN ROUTE de la liste, vers un même bâtiment

  const StockNeedReceiveScreen({super.key, required this.needNumber, required this.items});

  @override
  State<StockNeedReceiveScreen> createState() => _StockNeedReceiveScreenState();
}

class _Line {
  final StockDelivery d;
  final TextEditingController qty;
  final TextEditingController note = TextEditingController();
  String state = 'bon';

  _Line(this.d) : qty = TextEditingController(text: stockQty(d.sent));

  double get received => double.tryParse(qty.text.trim().replaceAll(',', '.')) ?? -1;

  double get gap => d.sent - received;

  bool get needsNote => gap > 1e-9 || state != 'bon';

  /// Problème qui empêche de confirmer cette ligne, sinon null.
  String? get problem {
    if (received < 0) return 'Indiquez la quantité reçue';
    if (received > d.sent + 1e-9) return 'Pas plus que l\'envoyé (${stockQty(d.sent)} ${d.unit})';
    if (needsNote && note.text.trim().isEmpty) return 'Expliquez l\'écart ou l\'état dans la remarque';
    return null;
  }

  void dispose() {
    qty.dispose();
    note.dispose();
  }
}

class _StockNeedReceiveScreenState extends State<StockNeedReceiveScreen> {
  static const _red = Color(0xFF9B1C1C);
  late final List<_Line> _lines = [for (final d in widget.items) _Line(d)];
  bool _tried = false; // après un premier essai : on montre les problèmes

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    super.dispose();
  }

  String get _farm => widget.items.first.farmName;

  Future<void> _confirm() async {
    setState(() => _tried = true);
    final bad = _lines.where((l) => l.problem != null).toList();
    if (bad.isNotEmpty) {
      stockSnack(context, '${bad.first.d.itemName} : ${bad.first.problem}');
      return;
    }
    final ok = await stockConfirm(
      context,
      title: 'Confirmer la réception ?',
      lines: [
        'Êtes-vous sûr de confirmer la réception de la liste ${widget.needNumber} à $_farm ?',
        for (final l in _lines)
          l.gap > 1e-9
              ? '⚠ ${l.d.itemName} : ${stockQty(l.received)} reçu(s) sur ${stockQty(l.d.sent)} ${l.d.unit}'
                    '${l.state == 'bon' ? '' : ' · ${stockArrivalStates[l.state]}'}'
              : '✓ ${l.d.itemName} : ${stockQty(l.received)} ${l.d.unit}'
                    '${l.state == 'bon' ? '' : ' · ${stockArrivalStates[l.state]}'}',
        'Ce qui est reçu entre dans le stock du bâtiment. Un écart est signalé ; rien ne revient en stock tout seul.',
      ],
      confirm: 'Oui, confirmer',
    );
    if (!ok || !mounted) return;
    try {
      await runBlocking(
        context,
        () => StockService.instance.receiveDeliveries([
          for (final l in _lines)
            (
              deliveryId: l.d.id,
              quantity: l.received,
              state: l.state,
              note: l.note.text.trim().isEmpty ? null : l.note.text.trim(),
            ),
        ]),
      );
      if (!mounted) return;
      stockSnack(context, 'Réception de la liste ${widget.needNumber} confirmée', ok: true);
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  Widget _round(IconData icon, VoidCallback? onTap) => Material(
    color: onTap == null ? const Color(0xFFF0F2EF) : StockColors.tealTint,
    shape: const CircleBorder(),
    child: InkWell(
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(8),
        child: Icon(icon, size: 20, color: onTap == null ? StockColors.muted : StockColors.tealDark),
      ),
    ),
  );

  void _setQty(_Line l, double v) => setState(() {
    l.qty.text = stockQty(v < 0 ? 0 : (v > l.d.sent ? l.d.sent : v));
  });

  Widget _lineCard(_Line l, int n) {
    final d = l.d;
    final v = l.received < 0 ? 0.0 : l.received;
    final problem = _tried ? l.problem : null;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: problem != null ? _red : StockColors.border, width: problem != null ? 1.5 : 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StockPhoto(fileId: d.photoFileId, fallback: d.categoryIcon, size: 40),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('$n. ${d.itemName}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                    Text(
                      [
                        'Envoyé : ${stockQty(d.sent)} ${d.unit}',
                        if (d.lotNumber.isNotEmpty && d.lotNumber != 'SANS-LOT') 'lot ${d.lotNumber}',
                        d.number,
                      ].join(' · '),
                      style: const TextStyle(fontSize: 12, color: StockColors.muted),
                    ),
                  ],
                ),
              ),
              if (l.gap > 1e-9 && l.received >= 0)
                StockTag('ÉCART −${stockQty(l.gap)}', background: const Color(0xFFFBE9E9), foreground: _red)
              else
                const StockTag('COMPLET', background: StockColors.okTint, foreground: StockColors.ok),
            ],
          ),
          const SizedBox(height: 10),
          const Text('Combien sont arrivés ?', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Row(
            children: [
              _round(Icons.remove_rounded, v > 0 ? () => _setQty(l, v - 1) : null),
              const SizedBox(width: 8),
              SizedBox(
                width: 90,
                child: TextField(
                  controller: l.qty,
                  textAlign: TextAlign.center,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  onChanged: (_) => setState(() {}),
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w900),
                  decoration: stockInput('').copyWith(labelText: '', isDense: true),
                ),
              ),
              const SizedBox(width: 6),
              // L'unité à côté du champ, pas dedans : elle cacherait le chiffre saisi.
              Text(
                d.unit,
                style: const TextStyle(fontWeight: FontWeight.w700, color: StockColors.muted),
              ),
              const SizedBox(width: 8),
              _round(Icons.add_rounded, v < d.sent ? () => _setQty(l, v + 1) : null),
            ],
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<String>(
            initialValue: l.state,
            isExpanded: true,
            decoration: stockInput('État à l\'arrivée').copyWith(isDense: true),
            items: [for (final e in stockArrivalStates.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) => setState(() => l.state = v ?? 'bon'),
          ),
          if (l.needsNote) ...[
            const SizedBox(height: 10),
            TextField(
              controller: l.note,
              maxLines: 2,
              onChanged: (_) => setState(() {}),
              decoration: stockInput('Remarque (obligatoire)', hint: 'ex. 1 flacon cassé, carton manquant…'),
            ),
          ],
          if (problem != null) ...[
            const SizedBox(height: 6),
            Text(
              problem,
              style: const TextStyle(fontSize: 12, color: _red, fontWeight: FontWeight.w700),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final gaps = _lines.where((l) => l.received >= 0 && l.gap > 1e-9).length;
    return Scaffold(
      backgroundColor: StockColors.surface,
      appBar: AppBar(
        backgroundColor: StockColors.tealDark,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Réception · ${widget.needNumber}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            Text('🏠 $_farm', style: const TextStyle(fontSize: 12, color: Colors.white70)),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 24),
        children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: StockColors.tealTint, borderRadius: BorderRadius.circular(12)),
            child: Text(
              '${_lines.length} produit${_lines.length > 1 ? 's' : ''} arrivé${_lines.length > 1 ? 's' : ''}. '
              'Tout est proposé comme reçu en entier et en bon état : corrigez seulement ce qui ne va pas, '
              'puis confirmez tout en bas.',
              style: const TextStyle(
                fontSize: 13,
                color: StockColors.tealDark,
                fontWeight: FontWeight.w600,
                height: 1.35,
              ),
            ),
          ),
          const SizedBox(height: 12),
          for (var i = 0; i < _lines.length; i++) _lineCard(_lines[i], i + 1),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
          decoration: const BoxDecoration(
            color: Colors.white,
            border: Border(top: BorderSide(color: StockColors.border)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (gaps > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    '$gaps produit${gaps > 1 ? 's' : ''} avec un écart : il sera signalé.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12, color: _red, fontWeight: FontWeight.w700),
                  ),
                ),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: StockColors.teal,
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _confirm,
                icon: const Icon(Icons.check_circle_outline_rounded),
                label: Text(
                  'Confirmer la réception (${_lines.length} produit${_lines.length > 1 ? 's' : ''})',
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
