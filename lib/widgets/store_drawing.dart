import 'package:flutter/material.dart';
import '../models/stock.dart';
import '../utils/stock_colors.dart';

/// Un magasin dessiné comme un petit entrepôt (même esprit que [FridgeDrawing]) : toit, enseigne
/// avec le nom, étagères plus ou moins remplies selon le nombre de lots, porte. Un appui l'ouvre.
class StoreDrawing extends StatelessWidget {
  final StockLocation store;
  final int fridgesCount;
  final VoidCallback? onTap;

  const StoreDrawing({super.key, required this.store, this.fridgesCount = 0, this.onTap});

  static const _wall = Color(0xFFF6EFE3);
  static const _roof = Color(0xFF0B5566);
  static const _shelf = Color(0xFF8A6A45);

  @override
  Widget build(BuildContext context) {
    final lots = store.lotsCount;
    // Cartons visibles sur les étagères : 0 si vide, jusqu'à 8 (2 étagères × 4).
    final boxes = lots == 0 ? 0 : lots.clamp(1, 8);
    return GestureDetector(
      onTap: onTap,
      child: Column(
        children: [
          // --- Toit ---
          SizedBox(
            height: 26,
            width: double.infinity,
            child: CustomPaint(painter: _RoofPainter(_roof)),
          ),
          // --- Façade ---
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 6),
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
            decoration: BoxDecoration(
              color: _wall,
              border: Border.all(color: const Color(0xFFD9CBB2)),
              boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 10, offset: Offset(0, 4))],
            ),
            child: Column(
              children: [
                // Enseigne
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                  decoration: BoxDecoration(color: StockColors.tealDark, borderRadius: BorderRadius.circular(6)),
                  child: Text(
                    store.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Colors.white, fontSize: 11.5, fontWeight: FontWeight.w800),
                  ),
                ),
                const SizedBox(height: 6),
                // Étagères
                for (var row = 0; row < 2; row++) ...[
                  SizedBox(
                    height: 16,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (var c = 0; c < 4; c++)
                          Expanded(
                            child: Container(
                              margin: const EdgeInsets.symmetric(horizontal: 2),
                              height: 13,
                              decoration: BoxDecoration(
                                color: row * 4 + c < boxes ? const Color(0xFFD4A15A) : Colors.transparent,
                                borderRadius: BorderRadius.circular(2),
                                border: row * 4 + c < boxes ? Border.all(color: const Color(0xFFA9783A)) : null,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  Container(height: 3, color: _shelf),
                  const SizedBox(height: 4),
                ],
                // Porte
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 34,
                      height: 26,
                      decoration: const BoxDecoration(
                        color: Color(0xFF6B7F86),
                        borderRadius: BorderRadius.vertical(top: Radius.circular(4)),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [for (var i = 0; i < 3; i++) Container(height: 1.5, color: Colors.white38)],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Container(height: 4, margin: const EdgeInsets.symmetric(horizontal: 2), color: const Color(0xFFB9C6CB)),
          const SizedBox(height: 6),
          Text(
            lots == 0
                ? 'vide'
                : '${store.itemsCount} article${store.itemsCount > 1 ? 's' : ''} · $lots lot${lots > 1 ? 's' : ''}',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: lots == 0 ? StockColors.muted : StockColors.ink,
            ),
          ),
          if (fridgesCount > 0)
            Text(
              '❄ $fridgesCount frigo${fridgesCount > 1 ? 's' : ''}',
              style: const TextStyle(fontSize: 11.5, color: StockColors.muted),
            ),
        ],
      ),
    );
  }
}

class _RoofPainter extends CustomPainter {
  final Color color;

  _RoofPainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Path()
      ..moveTo(0, size.height)
      ..lineTo(size.width * .5, 0)
      ..lineTo(size.width, size.height)
      ..close();
    canvas.drawPath(p, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _RoofPainter old) => old.color != color;
}
