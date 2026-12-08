import 'package:flutter/material.dart';
import '../../models/stock.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/blocking_loader.dart';
import '../../widgets/stock_widgets.dart';

/// Création / modification d'un lieu de stockage : un seul formulaire pour les magasins et
/// les frigos (maquette écran 03). Un frigo indique son magasin, sa plage de bonne
/// conservation et l'heure du relevé de température (fiche « Frigos pour vaccins »).
class StockLocationFormScreen extends StatefulWidget {
  final StockLocation? location;
  final List<StockLocation> magasins; // magasins actifs (pour « situé dans »)
  final String? initialType; // magasin | frigo (création)

  const StockLocationFormScreen({super.key, this.location, required this.magasins, this.initialType});

  @override
  State<StockLocationFormScreen> createState() => _StockLocationFormScreenState();
}

class _StockLocationFormScreenState extends State<StockLocationFormScreen> {
  late final StockLocation? _l = widget.location;
  late String _type = _l?.type ?? widget.initialType ?? 'magasin';
  late final _name = TextEditingController(text: _l?.name ?? '');
  late final _note = TextEditingController(text: _l?.note ?? '');
  late final _min = TextEditingController(text: _fmt(_l?.tempMin ?? 2));
  late final _max = TextEditingController(text: _fmt(_l?.tempMax ?? 8));
  late String? _parentId = _l?.parentId ?? (widget.magasins.length == 1 ? widget.magasins.first.id : null);
  late String _hour = _l?.readingHour ?? '22:00';
  String? _error;

  static String _fmt(double v) => stockQty(v);

  bool get _fridge => _type == 'frigo';

  /// Le type ne change plus quand le lieu contient du stock ou des frigos.
  bool get _typeLocked => _l != null && (_l.lotsCount > 0 || _l.fridgesCount > 0);

  @override
  void dispose() {
    for (final c in [_name, _note, _min, _max]) {
      c.dispose();
    }
    super.dispose();
  }

  double? _num(TextEditingController c) => double.tryParse(c.text.trim().replaceAll(',', '.'));

  Future<void> _pickHour() async {
    final parts = _hour.split(':');
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: int.parse(parts[0]), minute: int.parse(parts[1])),
      helpText: 'Heure du relevé de température',
    );
    if (t != null) {
      setState(() => _hour = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}');
    }
  }

  Future<void> _save() async {
    String? err;
    final min = _num(_min), max = _num(_max);
    if (_name.text.trim().isEmpty) {
      err = 'Le nom est obligatoire';
    } else if (_fridge && _parentId == null) {
      err = 'Indiquez dans quel magasin se trouve le frigo';
    } else if (_fridge && (min == null || max == null)) {
      err = 'Indiquez la plage de température (ex. 2 et 8)';
    } else if (_fridge && min! >= max!) {
      err = 'La température minimale doit être inférieure à la maximale';
    }
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    final body = {
      'name': _name.text.trim(),
      'type': _type,
      'note': _note.text.trim(),
      if (_fridge) ...{'parentId': _parentId, 'tempMin': min, 'tempMax': max, 'readingHour': _hour},
    };
    final what = _fridge ? 'frigo' : 'magasin';
    final parent = widget.magasins.where((m) => m.id == _parentId).firstOrNull?.name;
    final ok = await stockConfirm(
      context,
      title: _l == null ? 'Créer ce $what ?' : 'Enregistrer les modifications ?',
      lines: [
        _l == null
            ? 'Êtes-vous sûr de vouloir créer le $what « ${_name.text.trim()} » ?'
            : 'Êtes-vous sûr de vouloir enregistrer le $what « ${_name.text.trim()} » ?',
        if (_fridge && parent != null) 'Situé dans le magasin « $parent »',
        if (_fridge) 'Plage de température : ${_fmt(min!)} à ${_fmt(max!)} °C · relevé à $_hour',
      ],
      confirm: _l == null ? 'Oui, créer' : 'Oui, enregistrer',
    );
    if (!ok || !mounted) return;
    try {
      await runBlocking(context, () => StockService.instance.saveLocation(id: _l?.id, body: body));
      if (mounted) Navigator.pop(context, _type); // le type réellement enregistré (magasin | frigo)
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: StockColors.surface,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        foregroundColor: StockColors.ink,
        title: Text(
          _l == null ? 'Nouveau lieu de stockage' : 'Modifier « ${_l.name} »',
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
        children: [
          const _Label('Type de lieu'),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'magasin', label: Text('Magasin'), icon: Text('🏬')),
              ButtonSegment(value: 'frigo', label: Text('Frigo'), icon: Text('❄️')),
            ],
            selected: {_type},
            onSelectionChanged: _typeLocked ? null : (s) => setState(() => _type = s.first),
            style: ButtonStyle(
              backgroundColor: WidgetStateProperty.resolveWith(
                (s) => s.contains(WidgetState.selected) ? StockColors.tealTint : Colors.white,
              ),
            ),
          ),
          if (_typeLocked)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text(
                'Le type ne peut plus changer : ce lieu contient du stock ou des frigos.',
                style: TextStyle(fontSize: 12, color: StockColors.muted),
              ),
            ),
          const SizedBox(height: 16),
          TextField(
            controller: _name,
            textCapitalization: TextCapitalization.sentences,
            decoration: stockInput('Nom', hint: _fridge ? 'ex. EXT1' : 'ex. Magasin central'),
          ),
          if (_fridge) ...[
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: widget.magasins.any((m) => m.id == _parentId) ? _parentId : null,
              isExpanded: true,
              decoration: stockInput('Situé dans'),
              hint: Text(widget.magasins.isEmpty ? "Créez d'abord un magasin" : 'Choisir le magasin'),
              items: [for (final m in widget.magasins) DropdownMenuItem(value: m.id, child: Text('🏬 ${m.name}'))],
              onChanged: (v) => setState(() => _parentId = v),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: const Color(0xFFF0F2EF), borderRadius: BorderRadius.circular(12)),
              child: const Row(
                children: [
                  Expanded(
                    child: Text(
                      'Catégorie acceptée : uniquement celles « frigo obligatoire » (vaccins)',
                      style: TextStyle(fontSize: 13, color: StockColors.ink),
                    ),
                  ),
                  StockTag('AUTO', background: Colors.white, foreground: StockColors.muted),
                ],
              ),
            ),
            const SizedBox(height: 18),
            const _Label('Chaîne du froid'),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _min,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                    decoration: stockInput('Temp. min', suffix: '°C'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _max,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                    decoration: stockInput('Temp. max', suffix: '°C'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Material(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              child: ListTile(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: StockColors.border),
                ),
                leading: const Icon(Icons.schedule_rounded, color: StockColors.teal),
                title: const Text('Horaire du relevé', style: TextStyle(fontWeight: FontWeight.w700)),
                subtitle: const Text('Température et humidité', style: TextStyle(fontSize: 12)),
                trailing: Text(
                  _hour.replaceFirst(':00', 'h').replaceFirst(':', 'h'),
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: StockColors.tealDark),
                ),
                onTap: _pickHour,
              ),
            ),
          ],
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
            child: Text(
              _l != null
                  ? 'Enregistrer'
                  : _fridge
                  ? 'Créer le frigo'
                  : 'Créer le magasin',
            ),
          ),
        ],
      ),
    );
  }
}

class _Label extends StatelessWidget {
  final String text;

  const _Label(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text.toUpperCase(),
      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: .6, color: StockColors.muted),
    ),
  );
}
