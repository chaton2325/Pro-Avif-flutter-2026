import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/stock.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/blocking_loader.dart';
import '../../widgets/fridge_drawing.dart';
import '../../widgets/stock_widgets.dart';

/// Saisie du relevé (température + humidité) d'un ou de tous les frigos, comme sur la fiche
/// papier du client. Un frigo déjà relevé ce jour-là est prérempli : on le corrige.
/// Renvoie (pop) la liste des frigos hors plage.
class StockFridgeReadingScreen extends StatefulWidget {
  final DateTime date;
  final List<Fridge> fridges;

  const StockFridgeReadingScreen({super.key, required this.date, required this.fridges});

  @override
  State<StockFridgeReadingScreen> createState() => _StockFridgeReadingScreenState();
}

class _StockFridgeReadingScreenState extends State<StockFridgeReadingScreen> {
  late final Map<String, TextEditingController> _temp = {
    for (final f in widget.fridges)
      f.id: TextEditingController(text: f.day == null ? '' : stockQty1(f.day!.temperature)),
  };
  late final Map<String, TextEditingController> _hum = {
    for (final f in widget.fridges)
      f.id: TextEditingController(text: f.day?.humidity == null ? '' : stockQty1(f.day!.humidity!)),
  };
  String? _error;

  @override
  void dispose() {
    for (final c in [..._temp.values, ..._hum.values]) {
      c.dispose();
    }
    super.dispose();
  }

  double? _num(TextEditingController c) => double.tryParse(c.text.trim().replaceAll(',', '.'));

  Future<void> _save() async {
    final readings = <Map<String, dynamic>>[];
    for (final f in widget.fridges) {
      final t = _temp[f.id]!, h = _hum[f.id]!;
      if (t.text.trim().isEmpty && h.text.trim().isEmpty) continue; // frigo non relevé
      final temp = _num(t), hum = h.text.trim().isEmpty ? null : _num(h);
      if (temp == null) {
        setState(() => _error = '${f.name} : température invalide');
        return;
      }
      if (h.text.trim().isNotEmpty && (hum == null || hum < 0 || hum > 100)) {
        setState(() => _error = '${f.name} : humidité invalide (0 à 100 %)');
        return;
      }
      readings.add({'locationId': f.id, 'temperature': temp, 'humidity': hum});
    }
    if (readings.isEmpty) {
      setState(() => _error = "Saisissez la température d'au moins un frigo");
      return;
    }
    try {
      final out = await runBlocking(
        context,
        () => StockService.instance.saveReadings(DateFormat('yyyy-MM-dd').format(widget.date), readings),
      );
      if (mounted) Navigator.pop(context, out);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final hours = widget.fridges.map((f) => f.hour).toSet();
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
              hours.length == 1 ? 'Relevé de ${fridgeHour(hours.first)}' : 'Relevé des frigos',
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
            ),
            Text(
              DateFormat('dd/MM/yyyy').format(widget.date),
              style: const TextStyle(fontSize: 12, color: StockColors.muted),
            ),
          ],
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
        children: [
          for (final f in widget.fridges) _fridgeCard(f),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 4, bottom: 8),
              child: Text(_error!, style: const TextStyle(color: Color(0xFF9B1C1C))),
            ),
          const SizedBox(height: 8),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: StockColors.teal,
              padding: const EdgeInsets.symmetric(vertical: 15),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: _save,
            child: const Text('Enregistrer le relevé'),
          ),
        ],
      ),
    );
  }

  Widget _fridgeCard(Fridge f) {
    final t = _num(_temp[f.id]!);
    final status = t == null
        ? null
        : t < f.tempMin
        ? 'TROP FROID'
        : t > f.tempMax
        ? 'TROP CHAUD'
        : 'DANS LA PLAGE';
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: StockColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: Text(
                  '❄ ${f.name}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${stockQty(f.tempMin)} – ${stockQty(f.tempMax)} °C',
                style: const TextStyle(fontSize: 12, color: StockColors.muted),
              ),
              const Spacer(),
              if (status != null)
                StockTag(
                  status,
                  background: status == 'DANS LA PLAGE' ? StockColors.okTint : StockColors.warnTint,
                  foreground: status == 'DANS LA PLAGE' ? StockColors.ok : StockColors.warn,
                ),
            ],
          ),
          if (f.day != null)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                "Déjà relevé par ${f.day!.by}${f.day!.corrections > 0 ? ' (corrigé ${f.day!.corrections} fois)' : ''} : "
                "la nouvelle saisie le corrige ; chaque version reste visible dans l'historique du frigo.",
                style: const TextStyle(fontSize: 11.5, color: StockColors.muted),
              ),
            ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _temp[f.id],
                  onChanged: (_) => setState(() {}),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                  decoration: stockInput('Température', hint: 'ex. 6,3', suffix: '°C'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _hum[f.id],
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: stockInput('Humidité', hint: 'ex. 70,8', suffix: '%'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
