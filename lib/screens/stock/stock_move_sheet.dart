import 'package:flutter/material.dart';
import '../../models/stock.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/blocking_loader.dart';
import '../../widgets/stock_widgets.dart';

/// Déplacement d'un lot (maquette écran 11) : tout ou partie du lot vers un autre lieu
/// compatible — frigo pour un vaccin, magasin sinon. Le stock total ne change pas.
/// Renvoie true si le déplacement a été fait.
Future<bool> showStockMoveSheet(
  BuildContext context, {
  required String itemName,
  required String unit,
  required bool requiresFridge,
  required String lotId,
  required String lotNumber,
  required String fromLocationId,
  required String fromLocationName,
  required double available,
  bool toCheck = false,
}) async {
  final done = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: StockColors.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (_) => _MoveSheet(
      itemName: itemName,
      unit: unit,
      requiresFridge: requiresFridge,
      lotId: lotId,
      lotNumber: lotNumber,
      fromLocationId: fromLocationId,
      fromLocationName: fromLocationName,
      available: available,
      toCheck: toCheck,
    ),
  );
  return done == true;
}

class _MoveSheet extends StatefulWidget {
  final String itemName;
  final String unit;
  final bool requiresFridge;
  final String lotId;
  final String lotNumber;
  final String fromLocationId;
  final String fromLocationName;
  final double available;
  final bool toCheck;

  const _MoveSheet({
    required this.itemName,
    required this.unit,
    required this.requiresFridge,
    required this.lotId,
    required this.lotNumber,
    required this.fromLocationId,
    required this.fromLocationName,
    required this.available,
    required this.toCheck,
  });

  @override
  State<_MoveSheet> createState() => _MoveSheetState();
}

class _MoveSheetState extends State<_MoveSheet> {
  static const _reasons = ['Panne du frigo', 'Réorganisation', 'Rapprocher du bâtiment', 'Place libérée'];
  late final _qty = TextEditingController(text: stockQty(widget.available));
  final _note = TextEditingController();
  List<StockLocation>? _places;
  String? _toId;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _qty.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final all = await StockService.instance.locations();
      if (!mounted) return;
      setState(() {
        // Seuls les lieux compatibles, sauf celui de départ.
        _places = all
            .where((l) => l.isActive && l.isFridge == widget.requiresFridge && l.id != widget.fromLocationId)
            .toList();
        if (_places!.length == 1) _toId = _places!.first.id;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _submit() async {
    final q = double.tryParse(_qty.text.trim().replaceAll(',', '.'));
    String? err;
    if (_toId == null) {
      err = 'Choisissez où va ce lot';
    } else if (q == null || q <= 0) {
      err = 'Indiquez combien vous en déplacez';
    } else if (q > widget.available) {
      err = 'Au plus ${stockQty(widget.available)} ${widget.unit} dans ce lieu';
    }
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    final to = (_places ?? []).where((p) => p.id == _toId).map((p) => p.name).firstOrNull ?? '?';
    final ok = await stockConfirm(
      context,
      title: 'Déplacer ce lot ?',
      lines: [
        'Êtes-vous sûr de vouloir déplacer ${stockQty(q!)} ${widget.unit} de ${widget.itemName} (lot ${widget.lotNumber}) :',
        'De : ${widget.fromLocationName}',
        'Vers : $to',
      ],
      confirm: 'Oui, déplacer',
    );
    if (!ok || !mounted) return;
    try {
      await runBlocking(
        context,
        () => StockService.instance.moveLot(
          lotId: widget.lotId,
          toLocationId: _toId!,
          quantity: q,
          note: _note.text.trim().isEmpty ? null : _note.text.trim(),
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final places = _places;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Déplacer un lot', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            const Text(
              'Ranger tout ou partie de ce lot dans un autre lieu.',
              style: TextStyle(fontSize: 12.5, color: StockColors.muted),
            ),
            Text('${widget.itemName} · lot ${widget.lotNumber}', style: const TextStyle(color: StockColors.muted)),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xFFF0F2EF), borderRadius: BorderRadius.circular(12)),
              child: Row(
                children: [
                  Text(widget.requiresFridge ? '❄' : '🏬', style: const TextStyle(fontSize: 18)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Il est actuellement dans : ${widget.fromLocationName}',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  Text(
                    '${stockQty(widget.available)} ${widget.unit} dispo',
                    style: const TextStyle(color: StockColors.muted, fontSize: 12.5),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            const Text('Où voulez-vous le mettre ?', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            if (places == null && _error == null)
              const Center(child: CircularProgressIndicator(color: StockColors.teal))
            else
              DropdownButtonFormField<String>(
                initialValue: _toId,
                isExpanded: true,
                decoration: stockInput(
                  'Nouveau lieu',
                  helper: widget.requiresFridge
                      ? 'Seuls les frigos sont proposés pour un vaccin.'
                      : 'Seuls les magasins sont proposés (les frigos sont réservés aux vaccins).',
                ),
                hint: Text(
                  (places ?? []).isEmpty
                      ? (widget.requiresFridge ? 'Aucun autre frigo' : 'Aucun autre magasin')
                      : 'Choisir la destination',
                ),
                items: [
                  for (final p in places ?? <StockLocation>[])
                    DropdownMenuItem(
                      value: p.id,
                      child: Text(
                        '${p.isFridge ? '❄' : '🏬'} ${p.name}${p.parentName != null ? ' · ${p.parentName}' : ''}',
                      ),
                    ),
                ],
                onChanged: (v) => setState(() => _toId = v),
              ),
            const SizedBox(height: 14),
            const Text('Combien en déplacez-vous ?', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            TextField(
              controller: _qty,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: stockInput(
                'Quantité à déplacer',
                suffix: widget.unit,
                helper: 'Au plus ${stockQty(widget.available)} ${widget.unit} (tout le lot).',
              ),
            ),
            const SizedBox(height: 12),
            TextField(controller: _note, decoration: stockInput('Pourquoi ? (facultatif)')),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              children: [
                for (final r in _reasons)
                  ActionChip(
                    label: Text(r, style: const TextStyle(fontSize: 12)),
                    backgroundColor: _note.text == r ? StockColors.tealTint : Colors.white,
                    onPressed: () => setState(() => _note.text = r),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Le stock total de l\'article ne change pas : le lot passe seulement d\'un lieu à l\'autre.'
              '${widget.toCheck ? '\nCe lot est « à vérifier » : il le restera dans son nouveau lieu.' : ''}',
              style: const TextStyle(fontSize: 12, color: StockColors.muted, height: 1.35),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: Color(0xFF9B1C1C))),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: StockColors.teal,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: (places ?? []).isEmpty ? null : _submit,
              icon: const Icon(Icons.drive_file_move_outline),
              label: const Text('Déplacer le lot', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ],
        ),
      ),
    );
  }
}
