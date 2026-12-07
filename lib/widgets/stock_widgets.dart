import 'package:flutter/material.dart';
import '../services/stock_service.dart';
import '../utils/stock_colors.dart';

/// Confirmation avant une action importante : « Êtes-vous sûr de vouloir… » avec le détail
/// (quantités, article, bâtiment…). Renvoie true seulement si l'utilisateur confirme.
Future<bool> stockConfirm(
  BuildContext context, {
  required String title,
  required List<String> lines,
  String confirm = 'Oui, confirmer',
  bool danger = false,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < lines.length; i++)
              Padding(
                padding: EdgeInsets.only(bottom: i == lines.length - 1 ? 0 : 10),
                child: Text(
                  lines[i],
                  style: TextStyle(
                    fontSize: i == 0 ? 14.5 : 13,
                    height: 1.35,
                    fontWeight: i == 0 ? FontWeight.w600 : FontWeight.w400,
                    color: i == 0 ? StockColors.ink : StockColors.muted,
                  ),
                ),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: danger ? const Color(0xFF9B1C1C) : StockColors.teal),
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(confirm),
        ),
      ],
    ),
  );
  return ok == true;
}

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

/// Fenêtre « saisir un texte » qui possède son propre champ : le contrôleur n'est libéré
/// qu'une fois la fenêtre vraiment retirée (après l'animation de fermeture). Renvoie le texte
/// saisi (rogné), ou null si annulé.
Future<String?> showStockTextDialog(
  BuildContext context, {
  required String title,
  required String label,
  required String confirm,
  String? hint,
  String? message,
  String initial = '',
  int maxLines = 1,
  Color confirmColor = StockColors.teal,
}) => showDialog<String>(
  context: context,
  builder: (_) => _StockTextDialog(
    title: title,
    label: label,
    confirm: confirm,
    hint: hint,
    message: message,
    initial: initial,
    maxLines: maxLines,
    confirmColor: confirmColor,
  ),
);

class _StockTextDialog extends StatefulWidget {
  final String title, label, confirm, initial;
  final String? hint, message;
  final int maxLines;
  final Color confirmColor;

  const _StockTextDialog({
    required this.title,
    required this.label,
    required this.confirm,
    required this.initial,
    required this.maxLines,
    required this.confirmColor,
    this.hint,
    this.message,
  });

  @override
  State<_StockTextDialog> createState() => _StockTextDialogState();
}

class _StockTextDialogState extends State<_StockTextDialog> {
  late final _ctrl = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.message != null) ...[
          Text(widget.message!, style: const TextStyle(fontSize: 13, color: StockColors.muted)),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _ctrl,
          autofocus: true,
          maxLines: widget.maxLines,
          decoration: stockInput(widget.label, hint: widget.hint),
        ),
      ],
    ),
    actions: [
      TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
      FilledButton(
        style: FilledButton.styleFrom(backgroundColor: widget.confirmColor),
        onPressed: () => Navigator.pop(context, _ctrl.text.trim()),
        child: Text(widget.confirm),
      ),
    ],
  );
}
