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

/// Champ de recherche (loupe + croix pour effacer). [onChanged] est appelé à chaque frappe.
Widget stockSearchField(TextEditingController c, String label, VoidCallback onChanged) => TextField(
  controller: c,
  onChanged: (_) => onChanged(),
  textInputAction: TextInputAction.search,
  decoration: stockInput(label).copyWith(
    prefixIcon: const Icon(Icons.search_rounded),
    filled: true,
    fillColor: Colors.white,
    suffixIcon: c.text.isEmpty
        ? null
        : IconButton(
            tooltip: 'Effacer',
            icon: const Icon(Icons.close_rounded),
            onPressed: () {
              c.clear();
              onChanged();
            },
          ),
  ),
);

/// Texte « sans accents, en minuscules » pour comparer une recherche.
String stockFold(String s) {
  const from = 'àâäáãéèêëíìîïóòôöõúùûüçñ';
  const to = 'aaaaaeeeeiiiiooooouuuucn';
  final low = s.toLowerCase();
  final b = StringBuffer();
  for (final ch in low.split('')) {
    final i = from.indexOf(ch);
    b.write(i < 0 ? ch : to[i]);
  }
  return b.toString();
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
/// catégorie s'il n'en a pas. Partout où elle apparaît, un appui l'ouvre en grand (zoom
/// avec deux doigts) — sauf [zoomable] = false (ex. fiche où l'appui sert à changer la photo).
class StockPhoto extends StatelessWidget {
  final String? fileId;
  final String fallback;
  final double size;
  final bool zoomable;

  const StockPhoto({super.key, this.fileId, this.fallback = '📦', this.size = 48, this.zoomable = true});

  @override
  Widget build(BuildContext context) {
    final photo = _photo();
    if (!zoomable || fileId == null) return photo;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => showStockPhotoViewer(context, fileId!),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          photo,
          if (size >= 40)
            Positioned(
              right: 2,
              bottom: 2,
              child: Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(color: Colors.black45, borderRadius: BorderRadius.circular(6)),
                child: Icon(Icons.zoom_in_rounded, size: size >= 64 ? 16 : 12, color: Colors.white),
              ),
            ),
        ],
      ),
    );
  }

  Widget _photo() {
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

/// Photo d'un article en plein écran, sur fond noir : zoom et déplacement avec les doigts,
/// fermeture par la croix ou un appui sur la photo.
Future<void> showStockPhotoViewer(BuildContext context, String fileId) => showDialog<void>(
  context: context,
  barrierColor: Colors.black,
  useSafeArea: false,
  builder: (ctx) => Scaffold(
    backgroundColor: Colors.black,
    body: Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            onTap: () => Navigator.pop(ctx),
            child: InteractiveViewer(
              minScale: 1,
              maxScale: 5,
              child: Center(
                child: Image.network(
                  StockService.instance.photoUrl(fileId),
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Text('Photo indisponible', style: TextStyle(color: Colors.white70)),
                  loadingBuilder: (_, child, progress) =>
                      progress == null ? child : const CircularProgressIndicator(color: Colors.white),
                ),
              ),
            ),
          ),
        ),
        SafeArea(
          child: Align(
            alignment: Alignment.topRight,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: IconButton.filled(
                style: IconButton.styleFrom(backgroundColor: Colors.white24),
                tooltip: 'Fermer',
                icon: const Icon(Icons.close_rounded, color: Colors.white),
                onPressed: () => Navigator.pop(ctx),
              ),
            ),
          ),
        ),
      ],
    ),
  ),
);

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

/// Choix de PLUSIEURS éléments d'un coup (articles, matériel d'un bâtiment…) : recherche, cases
/// à cocher, « Tout cocher » sur le résultat de la recherche, bouton « Ajouter (N) ».
/// [already] : clés déjà présentes dans le formulaire, affichées cochées et grisées.
/// Renvoie les éléments cochés (liste vide ou null si rien).
Future<List<T>?> showStockMultiPicker<T>(
  BuildContext context, {
  required String title,
  required List<T> items,
  required String Function(T) keyOf,
  required String Function(T) labelOf,
  String Function(T)? subtitleOf,
  String Function(T)? trailingOf,
  String? Function(T)? photoOf,
  String Function(T)? iconOf,
  Set<String> already = const {},
}) => showModalBottomSheet<List<T>>(
  context: context,
  isScrollControlled: true,
  backgroundColor: StockColors.surface,
  shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
  builder: (_) => _StockMultiPicker<T>(
    title: title,
    items: items,
    keyOf: keyOf,
    labelOf: labelOf,
    subtitleOf: subtitleOf,
    trailingOf: trailingOf,
    photoOf: photoOf,
    iconOf: iconOf,
    already: already,
  ),
);

class _StockMultiPicker<T> extends StatefulWidget {
  final String title;
  final List<T> items;
  final String Function(T) keyOf;
  final String Function(T) labelOf;
  final String Function(T)? subtitleOf;
  final String Function(T)? trailingOf;
  final String? Function(T)? photoOf;
  final String Function(T)? iconOf;
  final Set<String> already;

  const _StockMultiPicker({
    required this.title,
    required this.items,
    required this.keyOf,
    required this.labelOf,
    this.subtitleOf,
    this.trailingOf,
    this.photoOf,
    this.iconOf,
    required this.already,
  });

  @override
  State<_StockMultiPicker<T>> createState() => _StockMultiPickerState<T>();
}

class _StockMultiPickerState<T> extends State<_StockMultiPicker<T>> {
  final Set<String> _picked = {};
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final shown = widget.items
        .where(
          (i) =>
              q.isEmpty ||
              widget.labelOf(i).toLowerCase().contains(q) ||
              (widget.subtitleOf?.call(i).toLowerCase().contains(q) ?? false),
        )
        .toList();
    final free = shown.where((i) => !widget.already.contains(widget.keyOf(i))).toList();
    final allPicked = free.isNotEmpty && free.every((i) => _picked.contains(widget.keyOf(i)));
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * .85,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(widget.title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
                  ),
                  if (free.isNotEmpty)
                    TextButton(
                      style: TextButton.styleFrom(foregroundColor: StockColors.teal),
                      onPressed: () => setState(() {
                        for (final i in free) {
                          allPicked ? _picked.remove(widget.keyOf(i)) : _picked.add(widget.keyOf(i));
                        }
                      }),
                      child: Text(allPicked ? 'Tout décocher' : 'Tout cocher'),
                    ),
                ],
              ),
            ),
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Cochez tout ce qu\'il faut, puis « Ajouter ».',
                style: TextStyle(fontSize: 12.5, color: StockColors.muted),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: TextField(
                onChanged: (v) => setState(() => _q = v),
                decoration: stockInput(
                  'Rechercher',
                ).copyWith(prefixIcon: const Icon(Icons.search_rounded), isDense: true),
              ),
            ),
            Expanded(
              child: shown.isEmpty
                  ? const Center(
                      child: Text('Aucun résultat', style: TextStyle(color: StockColors.muted)),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                      itemCount: shown.length,
                      itemBuilder: (_, n) {
                        final i = shown[n];
                        final k = widget.keyOf(i);
                        final there = widget.already.contains(k);
                        final on = there || _picked.contains(k);
                        final sub = widget.subtitleOf?.call(i);
                        return CheckboxListTile(
                          value: on,
                          activeColor: there ? StockColors.muted : StockColors.teal,
                          controlAffinity: ListTileControlAffinity.trailing,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                          onChanged: there
                              ? null
                              : (v) => setState(() => v == true ? _picked.add(k) : _picked.remove(k)),
                          secondary: StockPhoto(
                            fileId: widget.photoOf?.call(i),
                            fallback: widget.iconOf?.call(i) ?? '📦',
                            size: 42,
                          ),
                          title: Text(
                            widget.labelOf(i),
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: there ? StockColors.muted : StockColors.ink,
                            ),
                          ),
                          subtitle: Text(
                            [
                              if (there) 'déjà ajouté',
                              if (sub != null && sub.isNotEmpty) sub,
                              if (widget.trailingOf != null) widget.trailingOf!(i),
                            ].join(' · '),
                            style: const TextStyle(fontSize: 12),
                          ),
                        );
                      },
                    ),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: StockColors.teal,
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _picked.isEmpty
                      ? null
                      : () => Navigator.pop(context, [
                          for (final i in widget.items)
                            if (_picked.contains(widget.keyOf(i))) i,
                        ]),
                  icon: const Icon(Icons.playlist_add_rounded),
                  label: Text(_picked.isEmpty ? 'Cochez au moins un élément' : 'Ajouter (${_picked.length})'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
