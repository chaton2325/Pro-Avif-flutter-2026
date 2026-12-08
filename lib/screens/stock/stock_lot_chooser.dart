import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/stock.dart';
import '../../utils/stock_colors.dart';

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
