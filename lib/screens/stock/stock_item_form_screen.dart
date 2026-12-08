import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import '../../models/stock.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/blocking_loader.dart';
import '../../widgets/stock_widgets.dart';

/// Fiche article (maquette écran 04) : photo facultative (appareil photo ou galerie) qui
/// permet de reconnaître l'article à chaque réception, catégorie, unité de suivi, seuil
/// d'alerte, périssable, consommable, sensible.
class StockItemFormScreen extends StatefulWidget {
  final StockItem? item;
  final List<StockCategory> categories; // catégories actives
  final List<StockUnit> units; // toutes les unités (les désactivées ne sont plus proposées)
  final String? initialCategoryId;

  const StockItemFormScreen({
    super.key,
    this.item,
    required this.categories,
    required this.units,
    this.initialCategoryId,
  });

  @override
  State<StockItemFormScreen> createState() => _StockItemFormScreenState();
}

class _StockItemFormScreenState extends State<StockItemFormScreen> {
  late final StockItem? _i = widget.item;
  late final _name = TextEditingController(text: _i?.name ?? '');
  late final _doses = TextEditingController(text: _i?.dosesPerUnit?.toString() ?? '');
  late final _threshold = TextEditingController(text: _i == null ? '' : stockQty(_i.minThreshold));
  late final _note = TextEditingController(text: _i?.note ?? '');
  late String? _categoryId = _i?.categoryId ?? _initialCategory();
  late String? _unitId = _i?.unitId;
  late final List<StockUnit> _units = [...widget.units]; // + celles créées depuis cette fiche
  late bool _perishable = _i?.perishable ?? _category?.perishableDefault ?? true;
  late bool _consumable = _i?.consumable ?? true;
  late bool _sensitive = _i?.sensitive ?? false;
  late String? _photoId = _i?.photoFileId;
  String? _error;

  String? _initialCategory() {
    final id = widget.initialCategoryId;
    if (id != null && widget.categories.any((c) => c.id == id)) return id;
    return null;
  }

  StockCategory? get _category {
    for (final c in widget.categories) {
      if (c.id == _categoryId) return c;
    }
    return null;
  }

  /// Unités proposées : les actives, plus celle de l'article même si elle a été désactivée.
  List<StockUnit> get _unitChoices => _units.where((u) => u.isActive || u.id == _unitId).toList();

  /// Article déjà en stock : catégorie figée (lieux compatibles), et on ne peut pas le
  /// rendre périssable (ses lots n'ont pas de date).
  bool get _inStock => (_i?.stock ?? 0) > 0;

  @override
  void dispose() {
    for (final c in [_name, _doses, _threshold, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  // --- Nouvelle unité créée sans quitter la fiche ------------------------------------------
  Future<void> _createUnit() async {
    final name = await showStockTextDialog(
      context,
      title: 'Nouvelle unité de suivi',
      label: "Nom de l'unité",
      hint: 'ex. bidon de 5 L',
      confirm: 'Créer',
    );
    if (name == null || name.isEmpty || !mounted) return;
    try {
      final unit = await runBlocking(context, () => StockService.instance.createUnit(name));
      if (!mounted) return;
      setState(() {
        _units.add(unit);
        _unitId = unit.id; // choisie d'office
      });
      stockSnack(context, 'Unité « ${unit.name} » créée', ok: true);
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  // --- Photo -------------------------------------------------------------------------------
  Future<void> _pickPhoto() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_rounded, color: StockColors.teal),
              title: const Text('Prendre une photo'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_rounded, color: StockColors.teal),
              title: const Text('Choisir dans la galerie'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
            if (_photoId != null)
              ListTile(
                leading: const Icon(Icons.zoom_in_rounded, color: StockColors.teal),
                title: const Text('Voir la photo en grand'),
                onTap: () {
                  Navigator.pop(ctx);
                  showStockPhotoViewer(context, _photoId!);
                },
              ),
            if (_photoId != null)
              ListTile(
                leading: const Icon(Icons.delete_outline_rounded, color: Color(0xFF9B1C1C)),
                title: const Text('Retirer la photo'),
                onTap: () {
                  Navigator.pop(ctx);
                  setState(() => _photoId = null);
                },
              ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    // Photo réduite sur le téléphone : envoi rapide et sous la limite de 5 Mo du serveur.
    final XFile? picked;
    try {
      picked = await ImagePicker().pickImage(source: source, maxWidth: 1280, maxHeight: 1280, imageQuality: 75);
    } catch (e) {
      // ex. MissingPluginException : l'app doit être réinstallée (arrêt complet puis flutter run)
      if (mounted) stockSnack(context, "Impossible d'ouvrir l'appareil photo / la galerie : $e");
      return;
    }
    if (picked == null || !mounted) return;
    final file = picked;
    try {
      final id = await runBlocking(context, () async {
        final bytes = await file.readAsBytes();
        return StockService.instance.uploadPhoto(bytes, file.name);
      });
      if (mounted) setState(() => _photoId = id);
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  // --- Enregistrement ----------------------------------------------------------------------
  Future<void> _save() async {
    final threshold = _threshold.text.trim().isEmpty
        ? 0.0
        : double.tryParse(_threshold.text.trim().replaceAll(',', '.'));
    final doses = _doses.text.trim().isEmpty ? null : int.tryParse(_doses.text.trim());
    String? err;
    if (_name.text.trim().isEmpty) {
      err = 'La désignation est obligatoire';
    } else if (_categoryId == null) {
      err = 'Choisissez la catégorie';
    } else if (_unitId == null) {
      err = "Indiquez l'unité de suivi (flacon, boîte, pièce…)";
    } else if (threshold == null || threshold < 0) {
      err = "Seuil d'alerte invalide";
    } else if (_doses.text.trim().isNotEmpty && (doses == null || doses < 1)) {
      err = 'Nombre de doses invalide';
    }
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    final body = {
      'name': _name.text.trim(),
      'categoryId': _categoryId,
      'unitId': _unitId,
      'dosesPerUnit': doses,
      'minThreshold': threshold,
      'perishable': _perishable,
      'consumable': _consumable,
      'sensitive': _sensitive,
      'photoFileId': _photoId,
      'note': _note.text.trim(),
    };
    final unitName = _units.where((u) => u.id == _unitId).firstOrNull?.name ?? '';
    final ok = await stockConfirm(
      context,
      title: _i == null ? 'Créer cet article ?' : 'Enregistrer les modifications ?',
      lines: [
        '${_name.text.trim()} · ${_category?.name ?? ''} · compté en $unitName',
        ...stockItemParamLines(
          perishable: _perishable,
          consumable: _consumable,
          sensitive: _sensitive,
          threshold: threshold!,
          unit: unitName,
          doses: doses,
        ),
      ],
      confirm: _i == null ? 'Oui, créer' : 'Oui, enregistrer',
    );
    if (!ok || !mounted) return;
    try {
      await runBlocking(context, () => StockService.instance.saveItem(id: _i?.id, body: body));
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  /// Supprime l'article (après confirmation) ; renvoie « deleted » à l'écran appelant.
  Future<void> _delete() async {
    final deleted = await confirmAndDeleteStockItem(context, _i!);
    if (deleted && mounted) Navigator.pop(context, 'deleted');
  }

  @override
  Widget build(BuildContext context) {
    final cat = _category;
    return Scaffold(
      backgroundColor: StockColors.surface,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        foregroundColor: StockColors.ink,
        title: Text(
          _i == null ? 'Nouvel article' : 'Modifier l\'article',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          Center(
            child: GestureDetector(
              onTap: _pickPhoto,
              child: Column(
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      StockPhoto(fileId: _photoId, fallback: cat?.icon ?? '📷', size: 120, zoomable: false),
                      Positioned(
                        right: -6,
                        bottom: -6,
                        child: CircleAvatar(
                          radius: 18,
                          backgroundColor: StockColors.teal,
                          child: Icon(
                            _photoId == null ? Icons.add_a_photo_rounded : Icons.edit_rounded,
                            color: Colors.white,
                            size: 18,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _photoId == null ? 'Ajouter une photo (facultatif)' : 'Changer la photo',
                    style: const TextStyle(fontWeight: FontWeight.w700, color: StockColors.tealDark),
                  ),
                  const Text(
                    'Pour reconnaître l\'article à chaque réception',
                    style: TextStyle(fontSize: 12, color: StockColors.muted),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 20),
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.sentences,
            decoration: stockInput('Désignation', hint: 'ex. Vaccin Newcastle HB1'),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            initialValue: _categoryId,
            isExpanded: true,
            decoration: stockInput(
              'Catégorie',
              helper: _inStock ? 'Article en stock : la catégorie ne peut plus changer.' : null,
            ),
            hint: const Text('Choisir la catégorie'),
            items: [
              for (final c in widget.categories)
                DropdownMenuItem(value: c.id, child: Text('${c.icon} ${c.name}${c.requiresFridge ? '  · frigo' : ''}')),
            ],
            onChanged: _inStock
                ? null
                : (v) => setState(() {
                    _categoryId = v;
                    if (_i == null) _perishable = _category?.perishableDefault ?? _perishable;
                  }),
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            initialValue: _unitChoices.any((u) => u.id == _unitId) ? _unitId : null,
            isExpanded: true,
            decoration: stockInput(
              'Unité de suivi',
              helper: "Toutes les quantités de l'article sont comptées dans cette unité.",
            ),
            hint: const Text("Choisir l'unité"),
            items: [for (final u in _unitChoices) DropdownMenuItem(value: u.id, child: Text(u.name))],
            onChanged: (v) => setState(() => _unitId = v),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: StockColors.teal),
              onPressed: _createUnit,
              icon: const Icon(Icons.add_rounded, size: 18),
              label: const Text('Nouvelle unité'),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _threshold,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: stockInput('Seuil d\'alerte', hint: '0 = aucun'),
                ),
              ),
              if (cat?.requiresFridge ?? false) ...[
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _doses,
                    keyboardType: TextInputType.number,
                    decoration: stockInput('Doses / unité', hint: 'ex. 1000'),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 18),
          const Text(
            "PARAMÈTRES DE L'ARTICLE",
            style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: .6, color: StockColors.muted),
          ),
          const SizedBox(height: 8),
          StockSwitch(
            title: 'Périssable',
            subtitle: _inStock && !_perishable
                ? 'Article déjà en stock sans date : il ne peut plus devenir périssable.'
                : 'Date de péremption obligatoire à la réception ; le lot qui périme le plus tôt sort en premier.',
            value: _perishable,
            onChanged: _inStock && !_perishable ? null : (v) => setState(() => _perishable = v),
          ),
          const SizedBox(height: 8),
          StockSwitch(
            title: 'Consommable',
            subtitle: _consumable
                ? 'Utilisé et épuisé (vaccin, médicament, seringue…).'
                : 'Non consommable : revient au magasin ou passe d\'un bâtiment à l\'autre (abreuvoir…).',
            value: _consumable,
            onChanged: (v) => setState(() => _consumable = v),
          ),
          const SizedBox(height: 8),
          StockSwitch(
            title: 'Sensible',
            subtitle: 'Apparaît dans la liste des besoins dès qu\'il passe sous son seuil.',
            value: _sensitive,
            onChanged: (v) => setState(() => _sensitive = v),
          ),
          const SizedBox(height: 14),
          TextField(controller: _note, maxLines: 2, decoration: stockInput('Remarque (optionnel)')),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: Color(0xFF9B1C1C))),
          ],
          const SizedBox(height: 20),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: StockColors.teal,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: _save,
            child: Text(_i == null ? 'Créer l\'article' : 'Enregistrer'),
          ),
          if (_i != null) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFC62828),
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _delete,
              icon: const Icon(Icons.delete_forever_rounded),
              label: const Text("Supprimer l'article", style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ],
      ),
    );
  }
}

/// Les paramètres d'un article, en phrases (confirmation de création, fiche de stock).
List<String> stockItemParamLines({
  required bool perishable,
  required bool consumable,
  required bool sensitive,
  required double threshold,
  required String unit,
  int? doses,
}) => [
  perishable
      ? 'Périssable : date de péremption obligatoire à la réception'
      : 'Non périssable : pas de date de péremption',
  consumable
      ? 'Consommable : utilisé et épuisé'
      : 'Non consommable : suivi dans les bâtiments, peut revenir au magasin',
  sensitive ? 'Sensible : proposé dans la liste des besoins sous le seuil' : 'Non sensible',
  threshold > 0 ? "Seuil d'alerte : ${stockQty(threshold)} $unit" : "Pas de seuil d'alerte",
  if (doses != null) '$doses doses par $unit',
];

/// Confirme puis supprime un article. Vrai s'il a été supprimé.
Future<bool> confirmAndDeleteStockItem(BuildContext context, StockItem item) async {
  if (item.stock > 0) {
    stockSnack(
      context,
      "« ${item.name} » est encore en stock (${stockQty(item.stock)} ${item.unit}) : "
      "sortez ou déplacez d'abord ses lots.",
    );
    return false;
  }
  final ok = await stockConfirm(
    context,
    title: 'Supprimer « ${item.name} » ?',
    lines: [
      "Êtes-vous sûr de vouloir supprimer l'article « ${item.name} » ?",
      'Il ne sera plus proposé nulle part (réceptions, demandes, besoins).',
      "S'il a déjà servi, son historique (mouvements, livraisons) est gardé.",
    ],
    confirm: 'Oui, supprimer',
    danger: true,
  );
  if (!ok || !context.mounted) return false;
  try {
    final kept = await runBlocking(context, () => StockService.instance.deleteItem(item.id));
    if (context.mounted) {
      stockSnack(
        context,
        kept ? 'Article « ${item.name} » supprimé (historique gardé)' : 'Article « ${item.name} » supprimé',
        ok: true,
      );
    }
    return true;
  } catch (e) {
    if (context.mounted) stockSnack(context, e.toString());
    return false;
  }
}
