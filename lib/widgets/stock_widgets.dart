import 'package:flutter/material.dart';
import '../services/stock_service.dart';
import '../utils/stock_colors.dart';

void stockSnack(BuildContext context, String message, {bool ok = false}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: ok ? StockColors.ok : const Color(0xFF9B1C1C),
        behavior: SnackBarBehavior.floating,
      ),
    );
}

InputDecoration stockInput(String label, {String? hint, String? suffix, String? helper}) => InputDecoration(
  labelText: label,
  hintText: hint,
  suffixText: suffix,
  helperText: helper,
  helperMaxLines: 3,
  filled: true,
  fillColor: Colors.white,
  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: const BorderSide(color: StockColors.border),
  ),
  focusedBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(12),
    borderSide: const BorderSide(color: StockColors.teal, width: 1.6),
  ),
);

/// Photo d'un article (servie par le module de fichiers du serveur), ou l'icône de sa
/// catégorie s'il n'en a pas.
class StockPhoto extends StatelessWidget {
  final String? fileId;
  final String fallback;
  final double size;

  const StockPhoto({super.key, this.fileId, this.fallback = '📦', this.size = 48});

  @override
  Widget build(BuildContext context) {
    final placeholder = Center(
      child: Text(fallback, style: TextStyle(fontSize: size * .45)),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * .25),
      child: Container(
        width: size,
        height: size,
        color: StockColors.tealTint,
        child: fileId == null
            ? placeholder
            : Image.network(
                StockService.instance.photoUrl(fileId!),
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => placeholder,
                loadingBuilder: (_, child, progress) => progress == null
                    ? child
                    : const Center(
                        child: SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2, color: StockColors.teal),
                        ),
                      ),
              ),
      ),
    );
  }
}

/// Petite pastille (FRIGO, BAS, DÉSACTIVÉ…).
class StockTag extends StatelessWidget {
  final String text;
  final Color background;
  final Color foreground;

  const StockTag(
    this.text, {
    super.key,
    this.background = StockColors.tealTint,
    this.foreground = StockColors.tealDark,
  });

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
    decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(99)),
    child: Text(
      text,
      style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: foreground, letterSpacing: .3),
    ),
  );
}

/// Interrupteur OUI/NON avec explication, pour les formulaires du stock.
class StockSwitch extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const StockSwitch({super.key, required this.title, required this.subtitle, required this.value, this.onChanged});

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: StockColors.border),
    ),
    child: SwitchListTile(
      value: value,
      onChanged: onChanged,
      activeThumbColor: Colors.white,
      activeTrackColor: StockColors.teal,
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 12, color: StockColors.muted, height: 1.3)),
    ),
  );
}
