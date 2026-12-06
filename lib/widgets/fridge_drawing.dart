import 'package:flutter/material.dart';
import '../models/stock.dart';

/// Un frigo à vaccins dessiné comme un vrai : caisson blanc, écran digital en haut
/// (température + humidité du relevé), porte vitrée avec étagères et flacons, poignée et
/// pieds. Écran vert dans la plage ; orange hors plage avec un voyant qui clignote.
class FridgeDrawing extends StatefulWidget {
  final Fridge fridge;
  final FridgeReading? reading; // relevé affiché (souvent celui du jour)
  final VoidCallback? onTap;

  const FridgeDrawing({super.key, required this.fridge, this.reading, this.onTap});

  @override
  State<FridgeDrawing> createState() => _FridgeDrawingState();
}

class _FridgeDrawingState extends State<FridgeDrawing> with SingleTickerProviderStateMixin {
  late final AnimationController _blink = AnimationController(vsync: this, duration: const Duration(milliseconds: 700));

  static const _okText = Color(0xFF5CF08A);
  static const _warnText = Color(0xFFFFB547);

  bool get _alert => widget.reading != null && !widget.reading!.ok;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant FridgeDrawing old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (_alert && !_blink.isAnimating) {
      _blink.repeat(reverse: true);
    } else if (!_alert && _blink.isAnimating) {
      _blink
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.reading;
    final f = widget.fridge;
    final color = r == null
        ? Colors.white38
        : r.ok
        ? _okText
        : _warnText;
    return GestureDetector(
      onTap: widget.onTap,
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFFFDFEFE), Color(0xFFDCE4E7)],
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFB9C6CB)),
              boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 10, offset: Offset(0, 4))],
            ),
            child: Column(
              children: [
                // --- Écran digital ---
                Container(
                  padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F1A1E),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: const Color(0xFF2A3A40), width: 2),
                  ),
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '❄ ${f.name}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white70,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          AnimatedBuilder(
                            animation: _blink,
                            builder: (_, _) => Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: r == null
                                    ? Colors.white24
                                    : _alert
                                    ? Color.lerp(const Color(0xFF5A2A00), _warnText, _blink.value)
                                    : _okText,
                                boxShadow: [
                                  if (r != null && (!_alert || _blink.value > .5))
                                    BoxShadow(color: color.withValues(alpha: .7), blurRadius: 6),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      FittedBox(
                        child: Text(
                          r == null ? '--,- °C' : '${stockQty1(r.temperature)} °C',
                          style: TextStyle(
                            color: color,
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            letterSpacing: 1,
                          ),
                        ),
                      ),
                      Text(
                        r?.humidity == null ? '💧 --,- %' : '💧 ${stockQty1(r!.humidity!)} %',
                        style: TextStyle(
                          color: color.withValues(alpha: .85),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                // --- Porte vitrée avec étagères ---
                Stack(
                  children: [
                    Container(
                      height: 112,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [Color(0xFFD7EEF5), Color(0xFFB3D7E3)],
                        ),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF8FB3BF), width: 2),
                      ),
                      child: Column(
                        children: [
                          for (var shelf = 0; shelf < 3; shelf++)
                            Expanded(
                              child: Container(
                                decoration: BoxDecoration(
                                  border: shelf < 2
                                      ? const Border(bottom: BorderSide(color: Color(0xFF8FB3BF), width: 2))
                                      : null,
                                ),
                                alignment: Alignment.bottomCenter,
                                padding: const EdgeInsets.only(bottom: 1),
                                child: Text(
                                  _shelf(shelf, f.lotsCount),
                                  style: const TextStyle(fontSize: 13, height: 1),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    // Reflet de la vitre
                    Positioned(
                      left: 10,
                      top: 6,
                      bottom: 6,
                      child: Container(
                        width: 6,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: .45),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                    // Poignée
                    Positioned(
                      right: 4,
                      top: 30,
                      child: Container(
                        width: 5,
                        height: 44,
                        decoration: BoxDecoration(
                          color: const Color(0xFF5E7780),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          // Pieds
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 18),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [for (var i = 0; i < 2; i++) Container(width: 14, height: 5, color: const Color(0xFF5E7780))],
            ),
          ),
        ],
      ),
    );
  }

  /// Flacons posés sur chaque étagère selon le nombre de lots (vide = étagère vide).
  static String _shelf(int shelf, int lots) {
    if (lots == 0) return '';
    const patterns = ['💉💉🧪', '💉🧪🧪', '🧪💉'];
    final perShelf = (lots / 3).ceil();
    if (shelf >= ((lots + perShelf - 1) ~/ perShelf)) return '';
    return patterns[shelf];
  }
}

/// 6.3 → « 6,3 » (affichage à l'écran ; le message WhatsApp garde le point du client).
String stockQty1(double v) => v.toStringAsFixed(1).replaceAll('.', ',');
