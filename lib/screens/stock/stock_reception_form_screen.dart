import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/stock.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/blocking_loader.dart';
import '../../widgets/stock_widgets.dart';

/// Réception d'une livraison (maquette écran 16), par le magasinier : n° de bon de livraison, une ligne par lot. Elle part « à valider » : rien n'entre en stock
/// avant la validation du comptable. Sert aussi à corriger puis renvoyer une réception refusée.
/// Renvoie (pop) la réception enregistrée.
class StockReceptionFormScreen extends StatefulWidget {
  final StockReception? reception; // null = nouvelle réception

  const StockReceptionFormScreen({super.key, this.reception});

  @override
  State<StockReceptionFormScreen> createState() => _StockReceptionFormScreenState();
}

class _StockReceptionFormScreenState extends State<StockReceptionFormScreen> {
  final _api = StockService.instance;
  late final _deliveryNote = TextEditingController(text: widget.reception?.deliveryNote ?? '');
  late final _note = TextEditingController(text: widget.reception?.note ?? '');
  late final List<ReceptionLine> _lines = [...?widget.reception?.lines];

  List<StockItem>? _items;
  List<StockLocation> _locations = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in [_deliveryNote, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([_api.items(), _api.locations()]);
      if (!mounted) return;
      setState(() {
        _items = r[0] as List<StockItem>;
        _locations = r[1] as List<StockLocation>;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _editLine([int? index]) async {
    final line = await showModalBottomSheet<ReceptionLine>(
      context: context,
      isScrollControlled: true,
      backgroundColor: StockColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) =>
          _LineSheet(items: _items ?? [], locations: _locations, initial: index == null ? null : _lines[index]),
    );
    if (line == null || !mounted) return;
    setState(() => index == null ? _lines.add(line) : _lines[index] = line);
  }

  /// Plusieurs articles reçus d'un coup : on les coche, puis on saisit chaque lot à la suite
  /// (n° de lot, péremption, rangement, quantité). Un article peut être recoché pour un 2e lot.
  Future<void> _addItems() async {
    final picked = await showStockMultiPicker<StockItem>(
      context,
      title: 'Articles reçus',
      items: (_items ?? []).where((i) => i.isActive).toList(),
      keyOf: (i) => i.id,
      labelOf: (i) => i.name,
      subtitleOf: (i) => [i.categoryName ?? '', if (i.requiresFridge) '❄ frigo'].where((x) => x.isNotEmpty).join(' · '),
      trailingOf: (i) => i.unit,
      photoOf: (i) => i.photoFileId,
      iconOf: (i) => i.categoryIcon ?? '📦',
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    var added = 0;
    for (var n = 0; n < picked.length; n++) {
      final line = await showModalBottomSheet<ReceptionLine>(
        context: context,
        isScrollControlled: true,
        backgroundColor: StockColors.surface,
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
        builder: (_) => _LineSheet(
          items: _items ?? [],
          locations: _locations,
          presetItem: picked[n],
          step: picked.length > 1 ? '${n + 1} / ${picked.length}' : null,
        ),
      );
      if (!mounted) return;
      if (line == null) break; // fermé : on s'arrête là, le reste n'est pas ajouté
      setState(() => _lines.add(line));
      added++;
    }
    if (added < picked.length && mounted) {
      stockSnack(
        context,
        '${picked.length - added} article(s) non ajouté(s) : appuyez sur « Ajouter des articles » pour les saisir.',
      );
    }
  }

  Future<void> _submit() async {
    if (_lines.isEmpty) {
      setState(() => _error = 'Ajoutez au moins un lot reçu');
      return;
    }
    String? clean(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    final ok = await stockConfirm(
      context,
      title: 'Envoyer cette réception ?',
      lines: [
        'Êtes-vous sûr de vouloir envoyer pour validation ${_lines.length} lot(s) reçu(s) :',
        for (final l in _lines.take(10)) '• ${stockQty(l.quantity)} ${l.unit} de ${l.itemName} → ${l.locationName}',
        if (_lines.length > 10) '… et ${_lines.length - 10} autre(s)',
        "Rien n'entre en stock avant la validation du comptable.",
      ],
      confirm: 'Oui, envoyer',
    );
    if (!ok || !mounted) return;
    try {
      final saved = await runBlocking(
        context,
        () => _api.saveReception(
          id: widget.reception?.id,
          deliveryNote: clean(_deliveryNote),
          note: clean(_note),
          lines: _lines,
        ),
      );
      if (mounted) Navigator.pop(context, saved);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.reception;
    return Scaffold(
      backgroundColor: StockColors.surface,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        foregroundColor: StockColors.ink,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              r == null ? 'Nouvelle réception' : 'Corriger ${r.number}',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
            ),
            const Text('Livraison reçue au magasin', style: TextStyle(fontSize: 12, color: StockColors.muted)),
          ],
        ),
      ),
      body: _items == null && _error == null
          ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
              children: [
                if (r != null && r.refused && r.refuseReason != null)
                  Container(
                    margin: const EdgeInsets.only(bottom: 14),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: const Color(0xFFFBE9E9), borderRadius: BorderRadius.circular(12)),
                    child: Text(
                      'Refusée par ${r.refusedBy ?? '?'} : « ${r.refuseReason} »\nCorrigez puis renvoyez pour validation.',
                      style: const TextStyle(color: Color(0xFF9B1C1C), height: 1.35),
                    ),
                  ),
                TextField(
                  controller: _deliveryNote,
                  textCapitalization: TextCapitalization.characters,
                  decoration: stockInput('N° du bon de livraison (facultatif)', hint: 'ex. BL-2611-045'),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Text(
                      'LOTS REÇUS (${_lines.length})',
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: .6,
                        color: StockColors.muted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                for (var i = 0; i < _lines.length; i++) _lineCard(i),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: StockColors.teal,
                    side: const BorderSide(color: StockColors.teal),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: (_items ?? []).isEmpty ? null : _addItems,
                  icon: const Icon(Icons.playlist_add_rounded),
                  label: Text(
                    (_items ?? []).isEmpty && _items != null
                        ? "Aucun article : créez-les d'abord dans Paramétrage"
                        : 'Ajouter des articles reçus',
                  ),
                ),
                const SizedBox(height: 14),
                TextField(controller: _note, maxLines: 2, decoration: stockInput('Remarque (facultatif)')),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: const TextStyle(color: Color(0xFF9B1C1C))),
                ],
                const SizedBox(height: 18),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: StockColors.teal,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _submit,
                  icon: const Icon(Icons.send_rounded, size: 18),
                  label: Text(r?.refused == true ? 'Renvoyer pour validation' : 'Envoyer pour validation'),
                ),
                const SizedBox(height: 8),
                const Text(
                  "Le stock ne bouge qu'une fois la réception validée par le comptable.",
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12, color: StockColors.muted),
                ),
              ],
            ),
    );
  }

  Widget _lineCard(int i) {
    final l = _lines[i];
    final exp = l.expiryDate == null ? null : DateTime.tryParse(l.expiryDate!);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: l.hasGap ? const Color(0xFFF1D28F) : StockColors.border),
      ),
      child: ListTile(
        contentPadding: const EdgeInsets.fromLTRB(10, 4, 4, 4),
        onTap: () => _editLine(i),
        leading: StockPhoto(fileId: l.photoFileId, fallback: l.categoryIcon, size: 44),
        title: Text(l.itemName, style: const TextStyle(fontWeight: FontWeight.w800)),
        subtitle: Text(
          [
            l.noLot ? 'sans n° de lot' : 'lot ${l.lotNumber}',
            if (exp != null) 'exp. ${DateFormat('MM/yyyy').format(exp)}',
            '${l.locationType == 'frigo' ? '❄ ' : ''}${l.locationName}',
            if (l.hasGap) 'BL : ${stockQty(l.quantityDelivered!)} → compté : ${stockQty(l.quantity)}',
          ].join(' · '),
          style: TextStyle(fontSize: 12, color: l.hasGap ? StockColors.warn : StockColors.muted),
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('${stockQty(l.quantity)} ${l.unit}', style: const TextStyle(fontWeight: FontWeight.w800)),
            IconButton(
              tooltip: 'Retirer',
              icon: const Icon(Icons.close_rounded, size: 20, color: StockColors.muted),
              onPressed: () => setState(() => _lines.removeAt(i)),
            ),
          ],
        ),
      ),
    );
  }
}

/// Saisie d'un lot reçu : article (avec sa photo pour le reconnaître), n° de lot, péremption,
/// lieu de rangement (frigo pour un vaccin, magasin sinon), quantité du bon et comptée.
class _LineSheet extends StatefulWidget {
  final List<StockItem> items;
  final List<StockLocation> locations;
  final ReceptionLine? initial;
  final StockItem? presetItem; // article déjà coché dans la liste (saisie à la suite)
  final String? step; // « 2 / 5 »

  const _LineSheet({required this.items, required this.locations, this.initial, this.presetItem, this.step});

  @override
  State<_LineSheet> createState() => _LineSheetState();
}

class _LineSheetState extends State<_LineSheet> {
  late StockItem? _item = widget.presetItem ?? widget.items.where((i) => i.id == widget.initial?.itemId).firstOrNull;
  late String? _locationId = widget.initial?.locationId ?? _onlyPlace;

  String? get _onlyPlace {
    final p = _places;
    return p.length == 1 ? p.first.id : null;
  }

  late final _lot = TextEditingController(text: widget.initial?.noLot == false ? widget.initial!.lotNumber : '');
  late DateTime? _expiry = widget.initial?.expiryDate == null ? null : DateTime.tryParse(widget.initial!.expiryDate!);
  late final _qty = TextEditingController(text: widget.initial == null ? '' : stockQty(widget.initial!.quantity));
  late final _qtyBl = TextEditingController(
    text: widget.initial?.quantityDelivered == null ? '' : stockQty(widget.initial!.quantityDelivered!),
  );
  String? _error;

  @override
  void dispose() {
    for (final c in [_lot, _qty, _qtyBl]) {
      c.dispose();
    }
    super.dispose();
  }

  /// Lieux compatibles : frigos pour un article « frigo obligatoire », magasins sinon.
  List<StockLocation> get _places {
    final item = _item;
    if (item == null) return const [];
    return widget.locations.where((l) => l.isActive && l.isFridge == item.requiresFridge).toList();
  }

  double? _num(TextEditingController c) => double.tryParse(c.text.trim().replaceAll(',', '.'));

  Future<void> _pickItem() async {
    final picked = await showModalBottomSheet<StockItem>(
      context: context,
      isScrollControlled: true,
      backgroundColor: StockColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => _ItemPicker(items: widget.items),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _item = picked;
      final places = _places;
      if (!places.any((p) => p.id == _locationId)) _locationId = places.length == 1 ? places.first.id : null;
    });
  }

  Future<void> _pickExpiry() async {
    final now = DateTime.now();
    final d = await showDatePicker(
      context: context,
      initialDate: _expiry ?? DateTime(now.year + 1, now.month, now.day),
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 15),
      helpText: 'Date de péremption',
    );
    if (d != null) setState(() => _expiry = d);
  }

  void _ok() {
    final item = _item;
    final qty = _num(_qty);
    final bl = _qtyBl.text.trim().isEmpty ? null : _num(_qtyBl);
    String? err;
    if (item == null) {
      err = "Choisissez l'article";
    } else if (item.perishable && _lot.text.trim().isEmpty) {
      err = 'Le n° de lot est obligatoire (article périssable)';
    } else if (item.perishable && _expiry == null) {
      err = 'La date de péremption est obligatoire (article périssable)';
    } else if (_locationId == null) {
      err = 'Choisissez où le lot est rangé';
    } else if (qty == null || qty <= 0) {
      err = 'Quantité comptée invalide';
    } else if (_qtyBl.text.trim().isNotEmpty && (bl == null || bl <= 0)) {
      err = 'Quantité du bon invalide';
    }
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    final loc = widget.locations.firstWhere((l) => l.id == _locationId);
    Navigator.pop(
      context,
      ReceptionLine(
        itemId: item!.id,
        itemName: item.name,
        unit: item.unit,
        photoFileId: item.photoFileId,
        categoryIcon: item.categoryIcon ?? '📦',
        perishable: item.perishable,
        lotNumber: _lot.text.trim().isEmpty ? null : _lot.text.trim().toUpperCase(),
        expiryDate: _expiry == null ? null : DateFormat('yyyy-MM-dd').format(_expiry!),
        locationId: loc.id,
        locationName: loc.name,
        locationType: loc.type,
        quantity: qty!,
        quantityDelivered: bl,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    final places = _places;
    final qty = _num(_qty), bl = _num(_qtyBl);
    final gap = qty != null && bl != null && qty != bl;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * .9),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.initial != null
                    ? 'Modifier le lot'
                    : widget.step == null
                    ? 'Lot reçu'
                    : 'Lot reçu · ${widget.step}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              // Article : la photo permet de vérifier que c'est bien le bon produit.
              Material(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: _pickItem,
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: StockColors.border),
                    ),
                    child: Row(
                      children: [
                        StockPhoto(
                          fileId: item?.photoFileId,
                          fallback: item?.categoryIcon ?? '📦',
                          size: item == null ? 44 : 72,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: item == null
                              ? const Text('Choisir l\'article', style: TextStyle(color: StockColors.muted))
                              : Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(item.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                                    Text(
                                      [
                                        item.categoryName ?? '',
                                        item.dosesPerUnit != null
                                            ? '${item.unit} de ${item.dosesPerUnit} doses'
                                            : item.unit,
                                        if (!item.perishable) 'non périssable',
                                      ].where((s) => s.isNotEmpty).join(' · '),
                                      style: const TextStyle(fontSize: 12, color: StockColors.muted),
                                    ),
                                  ],
                                ),
                        ),
                        const Icon(Icons.unfold_more_rounded, color: StockColors.muted),
                      ],
                    ),
                  ),
                ),
              ),
              if (item != null) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _lot,
                  textCapitalization: TextCapitalization.characters,
                  decoration: stockInput(
                    item.perishable ? 'N° de lot (sur l\'emballage)' : 'N° de lot (facultatif)',
                    hint: 'ex. NDV-24117',
                  ),
                ),
                const SizedBox(height: 12),
                Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  child: ListTile(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                      side: const BorderSide(color: StockColors.border),
                    ),
                    leading: const Icon(Icons.event_rounded, color: StockColors.teal),
                    title: Text(
                      _expiry == null
                          ? (item.perishable ? 'Date de péremption' : 'Date de péremption (facultatif)')
                          : 'Périme le ${DateFormat('dd/MM/yyyy').format(_expiry!)}',
                      style: TextStyle(
                        fontWeight: _expiry == null ? FontWeight.w500 : FontWeight.w700,
                        color: _expiry == null ? StockColors.muted : StockColors.ink,
                      ),
                    ),
                    trailing: _expiry != null && !item.perishable
                        ? IconButton(
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () => setState(() => _expiry = null),
                          )
                        : null,
                    onTap: _pickExpiry,
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: places.any((p) => p.id == _locationId) ? _locationId : null,
                  isExpanded: true,
                  decoration: stockInput(
                    'Rangé dans',
                    helper: item.requiresFridge
                        ? 'Seuls les frigos sont proposés pour cet article.'
                        : 'Les frigos sont réservés aux vaccins.',
                  ),
                  hint: Text(
                    places.isEmpty
                        ? (item.requiresFridge ? 'Aucun frigo : créez-en un' : 'Aucun magasin : créez-en un')
                        : 'Choisir le lieu',
                  ),
                  items: [
                    for (final p in places)
                      DropdownMenuItem(
                        value: p.id,
                        child: Text(
                          '${p.isFridge ? '❄' : '🏬'} ${p.name}${p.parentName != null ? ' · ${p.parentName}' : ''}',
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => _locationId = v),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _qtyBl,
                        onChanged: (_) => setState(() {}),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: stockInput('Sur le bon', hint: 'facultatif', suffix: item.unit),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _qty,
                        onChanged: (_) => setState(() {}),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: stockInput('Compté', suffix: item.unit),
                      ),
                    ),
                  ],
                ),
                if (gap)
                  Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(color: StockColors.warnTint, borderRadius: BorderRadius.circular(10)),
                    child: Text(
                      'Écart avec le bon : ${stockQty(qty - bl)} ${item.unit}. '
                      "C'est la quantité comptée qui entrera en stock.",
                      style: const TextStyle(fontSize: 12.5, color: Color(0xFF6B4A06)),
                    ),
                  ),
              ],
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
                child: Text(
                  widget.initial != null
                      ? 'Enregistrer'
                      : widget.step == null || widget.step!.startsWith(widget.step!.split(' / ').last)
                      ? 'Ajouter ce lot'
                      : 'Ajouter ce lot et passer au suivant',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Choix d'un article avec recherche ; la photo aide à reconnaître le bon produit.
class _ItemPicker extends StatefulWidget {
  final List<StockItem> items;

  const _ItemPicker({required this.items});

  @override
  State<_ItemPicker> createState() => _ItemPickerState();
}

class _ItemPickerState extends State<_ItemPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final q = _q.trim().toLowerCase();
    final items = widget.items.where((i) => q.isEmpty || i.name.toLowerCase().contains(q)).toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SizedBox(
        height: MediaQuery.of(context).size.height * .8,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: TextField(
                autofocus: true,
                onChanged: (v) => setState(() => _q = v),
                decoration: stockInput(
                  'Rechercher un article',
                ).copyWith(prefixIcon: const Icon(Icons.search_rounded), isDense: true),
              ),
            ),
            Expanded(
              child: items.isEmpty
                  ? const Center(
                      child: Text('Aucun article', style: TextStyle(color: StockColors.muted)),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                      itemCount: items.length,
                      itemBuilder: (_, n) {
                        final i = items[n];
                        return ListTile(
                          onTap: () => Navigator.pop(context, i),
                          leading: StockPhoto(fileId: i.photoFileId, fallback: i.categoryIcon ?? '📦', size: 48),
                          title: Text(i.name, style: const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text(
                            [
                              i.categoryName ?? '',
                              i.unit,
                              if (i.requiresFridge) '❄ frigo',
                            ].where((s) => s.isNotEmpty).join(' · '),
                            style: const TextStyle(fontSize: 12),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
