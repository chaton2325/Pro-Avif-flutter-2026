import 'package:flutter/material.dart';
import '../../models/farm.dart';
import '../../models/stock.dart';
import '../../services/mongo_service.dart';
import '../../services/permission_service.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/blocking_loader.dart';
import '../../widgets/stock_widgets.dart';

/// Liste des besoins en brouillon (maquette écran 21). Les articles sensibles passés sous leur
/// seuil sont proposés tout seuls (AUTO), rangés par frigo ou magasin ; le magasinier ajoute
/// à la main les besoins prévus, puis envoie la liste à la direction. Une ligne peut indiquer le
/// bâtiment qui en a besoin : accordée, elle deviendra une livraison « à expédier ». Renvoie true si la liste
/// a changé (enregistrée, envoyée ou abandonnée).
/// Stock à jour par article (admin seulement), partagé avec les fenêtres d'ajout de ce fichier.
Map<String, StockAvailability> _stockNow = {};

/// « dispo 12 (stock 30) » : même disponible que dans la validation.
String _dispo(String itemId, String unit) {
  final a = _stockNow[itemId];
  if (a == null) return 'dispo 0 $unit';
  return a.stock == a.free
      ? 'dispo ${stockQty(a.free)} $unit'
      : 'dispo ${stockQty(a.free)} $unit (stock ${stockQty(a.stock)})';
}

class StockNeedEditScreen extends StatefulWidget {
  final StockNeed? need; // null : nouvelle liste (pré-remplie avec les propositions AUTO)

  const StockNeedEditScreen({super.key, this.need});

  @override
  State<StockNeedEditScreen> createState() => _StockNeedEditScreenState();
}

class _StockNeedEditScreenState extends State<StockNeedEditScreen> {
  final _api = StockService.instance;
  late final _note = TextEditingController(text: widget.need?.note ?? '');
  late String? _id = widget.need?.id;
  List<StockNeedLine>? _lines;
  List<StockItem> _items = [];
  List<StockLocation> _places = [];
  List<Farm> _farms = [];
  String? _filter; // locationId, '' = sans lieu, null = tous
  bool _dirty = false;
  bool _changed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([
        _api.items(),
        _api.locations(),
        MongoService().getFarms(),
        if (widget.need == null) _api.needSuggestions(),
      ]);
      final stockNow = PermissionService.instance.canSeeStockQty
          ? await _api.needsAvailability()
          : <String, StockAvailability>{};
      if (!mounted) return;
      _stockNow = stockNow;
      setState(() {
        _items = r[0] as List<StockItem>;
        _places = (r[1] as List<StockLocation>).where((l) => l.isActive).toList();
        // Compte rattaché à des bâtiments : il n'exprime des besoins que pour ceux-là.
        _farms = PermissionService.instance.visibleFarms(
          (r[2] as List<Farm>).where((f) => f.id != null).toList(),
          (f) => f.id,
        )..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        _lines = widget.need?.lines.toList() ?? (r[3] as List<StockNeedLine>);
        _dirty = widget.need == null && _lines!.isNotEmpty;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  /// Ajoute les articles sensibles passés sous leur seuil depuis la création de la liste.
  Future<void> _refreshAuto() async {
    try {
      final sug = await runBlocking(context, () => _api.needSuggestions());
      if (!mounted) return;
      final have = _lines!.map((l) => l.itemId).toSet();
      final added = sug.where((s) => !have.contains(s.itemId)).toList();
      setState(() {
        _lines!.addAll(added);
        if (added.isNotEmpty) _dirty = true;
      });
      stockSnack(
        context,
        added.isEmpty ? 'Aucune nouvelle alerte' : '${added.length} article(s) ajouté(s)',
        ok: added.isNotEmpty,
      );
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  Future<void> _editLine([int? index]) async {
    final res = await showModalBottomSheet<StockNeedLine>(
      context: context,
      isScrollControlled: true,
      backgroundColor: StockColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) =>
          _LineSheet(line: index == null ? null : _lines![index], items: _items, places: _places, farms: _farms),
    );
    if (res == null || !mounted) return;
    setState(() {
      if (index == null) {
        _lines!.add(res);
      } else {
        _lines![index] = res;
      }
      _dirty = true;
    });
  }

  /// Plusieurs besoins d'un coup : on coche les articles, puis une seule fenêtre pour leurs
  /// quantités, le bâtiment et le motif communs.
  Future<void> _addMany() async {
    final picked = await showStockMultiPicker<StockItem>(
      context,
      title: 'Articles à demander',
      items: _items.where((i) => i.isActive).toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase())),
      keyOf: (i) => i.id,
      labelOf: (i) => i.name,
      subtitleOf: (i) => i.categoryName ?? '',
      trailingOf: PermissionService.instance.canSeeStockQty ? (i) => _dispo(i.id, i.unit) : null,
      photoOf: (i) => i.photoFileId,
      iconOf: (i) => i.categoryIcon ?? '📦',
      already: {for (final l in _lines ?? <StockNeedLine>[]) l.itemId},
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    final res = await showModalBottomSheet<List<StockNeedLine>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: StockColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => _ManySheet(items: picked, farms: _farms),
    );
    if (res == null || res.isEmpty || !mounted) return;
    setState(() {
      _lines!.addAll(res);
      _dirty = true;
    });
    stockSnack(context, '${res.length} besoin(s) ajouté(s)', ok: true);
  }

  Future<void> _remove(int index) async {
    final l = _lines![index];
    final ok = await stockConfirm(
      context,
      title: 'Retirer ce produit de la liste ?',
      lines: ['Êtes-vous sûr de vouloir retirer ${stockQty(l.quantity)} ${l.unit} de ${l.itemName} de la liste ?'],
      confirm: 'Oui, retirer',
      danger: true,
    );
    if (!ok || !mounted) return;
    setState(() {
      _lines!.removeAt(index);
      _dirty = true;
    });
  }

  Future<bool> _save({bool quiet = false}) async {
    try {
      final saved = await runBlocking(
        context,
        () => _api.saveNeed(id: _id, lines: _lines!, note: _note.text.trim().isEmpty ? null : _note.text.trim()),
      );
      if (!mounted) return false;
      setState(() {
        _id = saved.id;
        _lines = saved.lines.toList();
        _dirty = false;
      });
      _changed = true;
      if (!quiet) stockSnack(context, 'Brouillon ${saved.number} enregistré', ok: true);
      return true;
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
      return false;
    }
  }

  Future<void> _send() async {
    if (_lines!.isEmpty) {
      stockSnack(context, 'Ajoutez au moins un besoin avant d\'envoyer');
      return;
    }
    final lines = _lines!;
    final noFarm = lines.where((l) => l.farmId == null).toList();
    if (noFarm.isNotEmpty) {
      stockSnack(
        context,
        'Choisissez le bâtiment de : ${noFarm.map((l) => l.itemName).join(', ')} (touchez la ligne en rouge)',
      );
      return;
    }
    final ok = await stockConfirm(
      context,
      title: 'Envoyer la liste à la direction ?',
      lines: [
        'Êtes-vous sûr de vouloir envoyer cette liste de ${lines.length} produit(s) à la direction ?',
        for (final l in lines.take(8))
          '• ${stockQty(l.quantity)} ${l.unit} ${l.itemName}${l.farmName == null ? '' : ' → ${l.farmName}'}',
        if (lines.length > 8) '… et ${lines.length - 8} autre(s)',
        'Une fois envoyée, la liste ne peut plus être modifiée.',
      ],
      confirm: 'Oui, envoyer',
    );
    if (!ok || !mounted) return;
    if ((_id == null || _dirty) && !await _save(quiet: true)) return;
    if (!mounted) return;
    try {
      final sent = await runBlocking(context, () => _api.sendNeed(_id!));
      if (!mounted) return;
      stockSnack(context, '${sent.number} envoyée à la direction', ok: true);
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  Future<void> _abandon() async {
    final ok = await stockConfirm(
      context,
      title: 'Abandonner ce brouillon ?',
      lines: ['La liste et ses ${_lines?.length ?? 0} produit(s) seront supprimés. Rien n\'a encore été envoyé.'],
      confirm: 'Oui, abandonner',
      danger: true,
    );
    if (!ok || !mounted) return;
    if (_id == null) {
      Navigator.pop(context, _changed);
      return;
    }
    try {
      await runBlocking(context, () => _api.deleteNeedDraft(_id!));
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  Future<void> _leave() async {
    if (!_dirty) {
      Navigator.pop(context, _changed);
      return;
    }
    final choice = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Modifications non enregistrées'),
        content: const Text('Enregistrer le brouillon avant de quitter ?'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(c, 'quit'), child: const Text('Quitter sans enregistrer')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: StockColors.teal),
            onPressed: () => Navigator.pop(c, 'save'),
            child: const Text('Enregistrer'),
          ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'save' && !await _save()) return;
    if (mounted) Navigator.pop(context, _changed);
  }

  @override
  Widget build(BuildContext context) {
    final lines = _lines;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _leave();
      },
      child: Scaffold(
        backgroundColor: StockColors.surface,
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          foregroundColor: StockColors.ink,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Liste des besoins', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
              Text(
                '${widget.need?.number ?? 'nouvelle'} · brouillon',
                style: const TextStyle(fontSize: 12, color: StockColors.muted),
              ),
            ],
          ),
          actions: [
            IconButton(
              tooltip: 'Ajouter les nouvelles alertes',
              icon: const Icon(Icons.notification_add_outlined),
              onPressed: lines == null ? null : _refreshAuto,
            ),
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'save') _save();
                if (v == 'abandon') _abandon();
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'save', child: Text('Enregistrer le brouillon')),
                PopupMenuItem(value: 'abandon', child: Text('Abandonner le brouillon')),
              ],
            ),
          ],
        ),
        body: _error != null
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_error!, style: const TextStyle(color: Color(0xFF9B1C1C))),
                    const SizedBox(height: 12),
                    OutlinedButton(onPressed: _load, child: const Text('Réessayer')),
                  ],
                ),
              )
            : lines == null
            ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
            : Column(
                children: [
                  _filters(lines),
                  Expanded(
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
                      children: [
                        _summary(lines),
                        if (lines.isEmpty)
                          Container(
                            margin: const EdgeInsets.only(bottom: 10),
                            padding: const EdgeInsets.all(18),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: StockColors.border),
                            ),
                            child: const Column(
                              children: [
                                Icon(Icons.playlist_add_rounded, size: 38, color: StockColors.muted),
                                SizedBox(height: 6),
                                Text(
                                  'La liste est vide.\nAjoutez tous les produits dont vous avez besoin : '
                                  'vous pouvez en cocher plusieurs d\'un coup.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: StockColors.muted, height: 1.4),
                                ),
                              ],
                            ),
                          ),
                        for (var i = 0; i < lines.length; i++)
                          if (_matches(lines[i])) _lineCard(i, lines[i]),
                        const SizedBox(height: 4),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: lines.isEmpty ? StockColors.teal : Colors.white,
                            foregroundColor: lines.isEmpty ? Colors.white : StockColors.teal,
                            side: const BorderSide(color: StockColors.teal, width: 1.5),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: _addMany,
                          icon: const Icon(Icons.add_circle_outline_rounded),
                          label: Text(
                            lines.isEmpty ? 'Ajouter des produits à la liste' : 'Ajouter d\'autres produits',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        const SizedBox(height: 14),
                        TextField(
                          controller: _note,
                          maxLines: 2,
                          onChanged: (_) => _dirty = true,
                          decoration: stockInput('Remarque pour la direction (facultatif)'),
                        ),
                      ],
                    ),
                  ),
                  SafeArea(
                    top: false,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: StockColors.teal,
                          minimumSize: const Size.fromHeight(50),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: _send,
                        icon: const Icon(Icons.send_rounded),
                        label: Text(
                          lines.isEmpty
                              ? 'Envoyer à la direction'
                              : 'Envoyer la liste (${lines.length} produit${lines.length > 1 ? 's' : ''})',
                          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  /// En-tête : combien de produits dans la liste, pour combien de bâtiments.
  Widget _summary(List<StockNeedLine> lines) {
    final farms = {for (final l in lines) l.farmName}.whereType<String>().toList()..sort();
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: StockColors.tealTint, borderRadius: BorderRadius.circular(12)),
      child: Row(
        children: [
          const Icon(Icons.checklist_rounded, color: StockColors.tealDark),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  lines.isEmpty
                      ? 'Une liste = plusieurs produits'
                      : 'Cette liste contient ${lines.length} produit${lines.length > 1 ? 's' : ''}',
                  style: const TextStyle(fontWeight: FontWeight.w800, color: StockColors.tealDark),
                ),
                Text(
                  lines.isEmpty
                      ? 'Ajoutez tout ce qu\'il vous faut, puis envoyez la liste en une fois. '
                            'La direction validera toute la liste.'
                      : farms.isEmpty
                      ? 'Touchez un produit pour changer sa quantité ou son bâtiment.'
                      : 'Pour : ${farms.join(', ')} · touchez un produit pour le modifier.',
                  style: const TextStyle(fontSize: 12.5, color: StockColors.tealDark, height: 1.35),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  bool _matches(StockNeedLine l) => _filter == null || (l.locationId ?? '') == _filter;

  Widget _filters(List<StockNeedLine> lines) {
    final seen = <String, String>{};
    for (final l in lines) {
      seen[l.locationId ?? ''] = l.locationId == null ? 'Sans lieu' : '${l.inFridge ? '❄' : '🏬'} ${l.locationName}';
    }
    if (seen.length < 2) return const SizedBox.shrink();
    Widget chip(String label, String? value) => Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(label, style: TextStyle(fontSize: 12.5, color: _filter == value ? Colors.white : StockColors.ink)),
        selected: _filter == value,
        showCheckmark: false,
        selectedColor: StockColors.teal,
        backgroundColor: Colors.white,
        onSelected: (_) => setState(() => _filter = value),
      ),
    );
    return Container(
      color: Colors.white,
      height: 50,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [chip('Tous', null), for (final e in seen.entries) chip(e.value, e.key)],
      ),
    );
  }

  Widget _lineCard(int index, StockNeedLine l) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _editLine(index),
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 10, 2, 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: l.farmId == null ? const Color(0xFFE0A0A0) : StockColors.border,
              width: l.farmId == null ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 11,
                backgroundColor: StockColors.tealTint,
                child: Text(
                  '${index + 1}',
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: StockColors.tealDark),
                ),
              ),
              const SizedBox(width: 8),
              StockPhoto(fileId: l.photoFileId, fallback: l.categoryIcon, size: 44),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            l.itemName,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        if (l.auto) ...[
                          const SizedBox(width: 6),
                          const StockTag('AUTO', background: StockColors.tealTint, foreground: StockColors.tealDark),
                        ],
                      ],
                    ),
                    Text(
                      [
                        l.farmName != null ? '🏠 ${l.farmName}' : '⚠ bâtiment à choisir',
                        l.locationId == null ? 'sans lieu' : '${l.inFridge ? '❄' : '🏬'} ${l.locationName}',
                        if (PermissionService.instance.canSeeStockQty) _dispo(l.itemId, l.unit),
                        if (l.reason != null && l.reason!.isNotEmpty) l.reason!,
                      ].join(' · '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: StockColors.muted),
                    ),
                  ],
                ),
              ),
              Text(
                '${stockQty(l.quantity)} ${l.unit}',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: StockColors.tealDark),
              ),
              IconButton(
                tooltip: 'Retirer ce produit',
                icon: const Icon(Icons.delete_outline_rounded, color: Color(0xFF9B1C1C), size: 22),
                onPressed: () => _remove(index),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Ajout ou modification d'une ligne : article (à l'ajout), lieu, quantité, motif.
class _LineSheet extends StatefulWidget {
  final StockNeedLine? line;
  final List<StockItem> items;
  final List<StockLocation> places;
  final List<Farm> farms;

  const _LineSheet({this.line, required this.items, required this.places, required this.farms});

  @override
  State<_LineSheet> createState() => _LineSheetState();
}

class _LineSheetState extends State<_LineSheet> {
  late final _qty = TextEditingController(text: widget.line == null ? '' : stockQty(widget.line!.quantity));
  late final _reason = TextEditingController(text: widget.line?.reason ?? '');
  late String? _itemId = widget.line?.itemId;
  late String? _placeId = widget.line?.locationId;
  // Bâtiment : celui de la ligne, ou d'office le seul bâtiment possible.
  late String? _farmId = widget.line?.farmId ?? (widget.farms.length == 1 ? widget.farms.first.id : null);
  String? _error;

  @override
  void dispose() {
    _qty.dispose();
    _reason.dispose();
    super.dispose();
  }

  StockItem? get _item => widget.items.where((i) => i.id == _itemId).firstOrNull;

  /// Lieux compatibles : frigos pour un article « frigo », magasins sinon.
  List<StockLocation> get _choices {
    final item = _item;
    if (item == null) return widget.places;
    return widget.places.where((p) => p.isFridge == item.requiresFridge).toList();
  }

  void _ok() {
    final q = double.tryParse(_qty.text.trim().replaceAll(',', '.'));
    final item = _item;
    String? err;
    if (widget.line == null && item == null) {
      err = 'Choisissez l\'article';
    } else if (_farmId == null || !widget.farms.any((f) => f.id == _farmId)) {
      err = 'Choisissez le bâtiment qui en a besoin';
    } else if (q == null || q <= 0) {
      err = 'Quantité invalide';
    }
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    final place = widget.places.where((p) => p.id == _placeId).firstOrNull;
    final farm = widget.farms.where((f) => f.id == _farmId).firstOrNull;
    final reason = _reason.text.trim().isEmpty ? null : _reason.text.trim();
    final base = widget.line;
    final line = base != null
        ? StockNeedLine(
            id: base.id,
            itemId: base.itemId,
            itemName: base.itemName,
            unit: base.unit,
            categoryIcon: base.categoryIcon,
            photoFileId: base.photoFileId,
            locationId: place?.id,
            locationName: place?.name,
            locationType: place?.type,
            farmId: farm?.id,
            farmName: farm?.name,
            quantity: q!,
            reason: reason,
            auto: base.auto,
            stockAtCreation: base.stockAtCreation,
            threshold: base.threshold,
          )
        : StockNeedLine(
            itemId: item!.id,
            itemName: item.name,
            unit: item.unit,
            categoryIcon: item.categoryIcon ?? '📦',
            photoFileId: item.photoFileId,
            locationId: place?.id,
            locationName: place?.name,
            locationType: place?.type,
            farmId: farm?.id,
            farmName: farm?.name,
            quantity: q!,
            reason: reason,
            stockAtCreation: item.stock,
            threshold: item.minThreshold,
          );
    Navigator.pop(context, line);
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    final choices = _choices;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.line == null ? 'Ajouter un besoin' : widget.line!.itemName,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            if (widget.line?.auto == true)
              Text(
                PermissionService.instance.canSeeStockQty
                    ? 'Proposé automatiquement (seuil ${stockQty(widget.line!.threshold)}) · '
                          'aujourd\'hui : ${_dispo(widget.line!.itemId, widget.line!.unit)}'
                    : 'Proposé automatiquement (stock bas)',
                style: const TextStyle(color: StockColors.muted),
              ),
            const SizedBox(height: 14),
            if (widget.line == null) ...[
              DropdownButtonFormField<String>(
                initialValue: _itemId,
                isExpanded: true,
                decoration: stockInput('Article'),
                items: [
                  for (final i in widget.items)
                    DropdownMenuItem(
                      value: i.id,
                      child: Text(
                        '${i.categoryIcon ?? ''} ${i.name}'
                        '${PermissionService.instance.canSeeStockQty ? ' · ${_dispo(i.id, i.unit)}' : ''}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) => setState(() {
                  _itemId = v;
                  if (!_choices.any((p) => p.id == _placeId)) _placeId = null;
                }),
              ),
              const SizedBox(height: 12),
            ],
            DropdownButtonFormField<String?>(
              initialValue: choices.any((p) => p.id == _placeId) ? _placeId : null,
              isExpanded: true,
              decoration: stockInput('Pour le lieu (facultatif)'),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('— Sans lieu —')),
                for (final p in choices)
                  DropdownMenuItem<String?>(value: p.id, child: Text('${p.isFridge ? '❄' : '🏬'} ${p.name}')),
              ],
              onChanged: (v) => setState(() => _placeId = v),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String?>(
              initialValue: widget.farms.any((f) => f.id == _farmId) ? _farmId : null,
              isExpanded: true,
              decoration: stockInput(
                'Pour quel bâtiment ?',
                helper: 'Obligatoire · accordé, il deviendra une livraison à expédier vers ce bâtiment',
              ),
              hint: const Text('Choisir le bâtiment'),
              items: [for (final f in widget.farms) DropdownMenuItem<String?>(value: f.id, child: Text(f.name))],
              onChanged: (v) => setState(() => _farmId = v),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _qty,
              autofocus: widget.line != null,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: stockInput('Quantité demandée', suffix: item?.unit ?? widget.line?.unit),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _reason,
              decoration: stockInput('Motif', hint: 'ex. vaccination Tomdjo 3 le 12/12, nouvelle bande…'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: Color(0xFF9B1C1C))),
            ],
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: StockColors.teal,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _ok,
              child: Text(widget.line == null ? 'Ajouter' : 'Enregistrer'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Quantités de plusieurs articles cochés d'un coup, avec un bâtiment et un motif communs
/// (chaque ligne reste modifiable ensuite, une par une).
class _ManySheet extends StatefulWidget {
  final List<StockItem> items;
  final List<Farm> farms;

  const _ManySheet({required this.items, required this.farms});

  @override
  State<_ManySheet> createState() => _ManySheetState();
}

class _ManySheetState extends State<_ManySheet> {
  late final _qty = {for (final i in widget.items) i.id: TextEditingController()};
  final _reason = TextEditingController();
  late String? _farmId = widget.farms.length == 1 ? widget.farms.first.id : null;
  String? _error;

  @override
  void dispose() {
    for (final c in _qty.values) {
      c.dispose();
    }
    _reason.dispose();
    super.dispose();
  }

  double? _q(String id) => double.tryParse(_qty[id]!.text.trim().replaceAll(',', '.'));

  void _ok() {
    if (_farmId == null) {
      setState(() => _error = 'Choisissez le bâtiment qui en a besoin');
      return;
    }
    final bad = widget.items.where((i) => (_q(i.id) ?? 0) <= 0).toList();
    if (bad.isNotEmpty) {
      setState(() => _error = 'Quantité manquante ou invalide : ${bad.map((i) => i.name).join(', ')}');
      return;
    }
    final farm = widget.farms.where((f) => f.id == _farmId).firstOrNull;
    final reason = _reason.text.trim().isEmpty ? null : _reason.text.trim();
    Navigator.pop(context, [
      for (final i in widget.items)
        StockNeedLine(
          itemId: i.id,
          itemName: i.name,
          unit: i.unit,
          categoryIcon: i.categoryIcon ?? '📦',
          photoFileId: i.photoFileId,
          farmId: farm?.id,
          farmName: farm?.name,
          quantity: _q(i.id)!,
          reason: reason,
          stockAtCreation: i.stock,
          threshold: i.minThreshold,
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .9),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${widget.items.length} besoin(s) à ajouter',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String?>(
                initialValue: _farmId,
                isExpanded: true,
                decoration: stockInput(
                  'Pour quel bâtiment ? (pour tous ces produits)',
                  helper: 'Obligatoire · accordés, ils deviendront des livraisons à expédier vers ce bâtiment',
                ),
                hint: const Text('Choisir le bâtiment'),
                items: [for (final f in widget.farms) DropdownMenuItem<String?>(value: f.id, child: Text(f.name))],
                onChanged: (v) => setState(() => _farmId = v),
              ),
              const SizedBox(height: 12),
              for (final i in widget.items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    children: [
                      StockPhoto(fileId: i.photoFileId, fallback: i.categoryIcon ?? '📦', size: 38),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(i.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                            Text(
                              PermissionService.instance.canSeeStockQty ? _dispo(i.id, i.unit) : i.unit,
                              style: const TextStyle(fontSize: 12, color: StockColors.muted),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 110,
                        child: TextField(
                          controller: _qty[i.id],
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: stockInput('Quantité', suffix: i.unit).copyWith(isDense: true),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 4),
              TextField(
                controller: _reason,
                decoration: stockInput('Motif (pour tous)', hint: 'ex. vaccination Tomdjo 3 le 12/12, nouvelle bande…'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(_error!, style: const TextStyle(color: Color(0xFF9B1C1C))),
              ],
              const SizedBox(height: 16),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: StockColors.teal,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _ok,
                child: Text('Ajouter ${widget.items.length} besoin(s)'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
