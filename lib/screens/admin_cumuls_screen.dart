import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/farm.dart';
import '../models/formula.dart';
import '../models/lot_headcount.dart' show RoomHeadcount;
import '../models/cumul.dart';
import '../models/exit_reason.dart';
import '../models/farm_daily_report.dart' show ExitCumulRow;
import '../services/mongo_service.dart';
import '../utils/daily_report_colors.dart';
import '../widgets/daily_report_widgets.dart';
import 'farm_feed_cumul_history_screen.dart';
import 'lot_egg_cumul_history_screen.dart';
import 'lot_mortality_cumul_history_screen.dart';

/// Cumuls — réservé à l'admin.
/// Œufs : compteur manuel, totalement indépendant du stock actuel (AdminLotEggStocksScreen) —
/// une ferme peut avoir un stock d'OAC de 10 en salle 1 et un cumul de 100 sur cette même
/// salle. Chaque saisie REMPLACE le cumul déjà existant de la salle.
/// Aliment : DIFFÉRENT — la consommation cumulée par salle, par ALIMENT (référentiel
/// "formulas" du module Usine Aliment — RL0, RL1, etc., jamais modifié ici, uniquement lu) et
/// par sexe (F/M), incrémentée automatiquement par chaque rapport journalier validé. Cet écran
/// ne gère que sa VALEUR DE DÉPART (une salle peut déjà avoir consommé un aliment avant que ce
/// lot ne soit suivi ici).
/// Mortalité : même principe que aliment — par salle et par sexe (F/M), incrémentée
/// automatiquement par les rapports validés. Le total ferme (mortality.cumulativeFemale/Male,
/// utilisé pour le taux de mortalité) reste dérivé de la somme des salles + la clinique.
class AdminCumulsScreen extends StatefulWidget {
  const AdminCumulsScreen({super.key});

  @override
  State<AdminCumulsScreen> createState() => _AdminCumulsScreenState();
}

class _AdminCumulsScreenState extends State<AdminCumulsScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 4, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DailyReportColors.surface,
      appBar: dailyReportAppBar(
        'Cumuls',
        subtitle: 'Aliment, mortalité & sorties : cumulés auto · Œufs : compteur manuel',
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          tabs: const [
            Tab(text: 'Aliment'),
            Tab(text: 'Œufs'),
            Tab(text: 'Mortalité'),
            Tab(text: 'Sorties'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: const [
          _FeedCumulTab(),
          _EggCumulTab(),
          _MortalityCumulTab(),
          _ExitCumulTab(),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Aliment (consommation cumulée par salle/sexe — cet écran ne gère que la valeur de départ)
// ---------------------------------------------------------------------------

class _FeedCumulTab extends StatefulWidget {
  const _FeedCumulTab();

  @override
  State<_FeedCumulTab> createState() => _FeedCumulTabState();
}

class _FeedCumulTabState extends State<_FeedCumulTab> {
  final MongoService _mongoService = MongoService();
  List<Farm> _farms = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final farms = List.of(await _mongoService.getFarms())
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (!mounted) return;
    setState(() {
      _farms = farms;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return _loading
        ? const Center(child: CircularProgressIndicator(color: DailyReportColors.green700))
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(color: DailyReportColors.purple600.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
                  child: const Text(
                    "La consommation cumulée par salle, par aliment et par sexe s'incrémente "
                    "automatiquement à chaque rapport journalier validé. Ici, on ne saisit que la "
                    "valeur de DÉPART (avant le suivi dans l'appli) : une nouvelle saisie REMPLACE "
                    "la valeur existante de la salle et de l'aliment concernés.",
                    style: TextStyle(fontSize: 12, color: DailyReportColors.purple600, fontWeight: FontWeight.w600),
                  ),
                ),
                const DailyReportSectionLabel('Par ferme'),
                if (_farms.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 30),
                    child: Center(child: Text('Aucun bâtiment trouvé.', style: TextStyle(color: Colors.grey.shade500))),
                  )
                else
                  DailyReportFarmGrid(children: [for (final f in _farms) _farmCard(f)]),
              ],
            ),
          );
  }

  Widget _farmCard(Farm f) {
    return DailyReportFarmGridCard(
      title: f.name,
      accentColor: DailyReportColors.purple600,
      onTap: () async {
        await Navigator.push(context, MaterialPageRoute(builder: (_) => AdminFeedCumulEditScreen(farm: f)));
        _load();
      },
    );
  }
}

/// Saisie de la valeur de DÉPART du cumul de consommation aliment, par salle, par ALIMENT
/// (référentiel "formulas" du module Usine Aliment — RL0, RL1, etc., jamais modifié ici,
/// uniquement lu comme dans AdminFarmFeedStocksScreen) et par sexe (F/M) — pour une ferme +
/// un lot. Une saisie à la fois (salle + aliment + F/M) via une boîte de dialogue, REMPLACE
/// la valeur déjà existante pour cette combinaison, jamais une addition.
class AdminFeedCumulEditScreen extends StatefulWidget {
  final Farm farm;

  const AdminFeedCumulEditScreen({super.key, required this.farm});

  @override
  State<AdminFeedCumulEditScreen> createState() => _AdminFeedCumulEditScreenState();
}

class _AdminFeedCumulEditScreenState extends State<AdminFeedCumulEditScreen> {
  final MongoService _mongoService = MongoService();
  List<String> _lotNumbers = [];
  String? _selectedLot;
  bool _loadingLots = true;
  List<Formula> _formulas = [];
  LotFeedCumul? _existingCumul;

  @override
  void initState() {
    super.initState();
    _loadLots();
    _loadFormulas();
  }

  Future<void> _loadFormulas() async {
    final formulas = List.of(await _mongoService.getAllFormulas())
      ..retainWhere((f) => f.isActive)
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (!mounted) return;
    setState(() => _formulas = formulas);
  }

  Future<void> _loadLots() async {
    final lots = List.of(await _mongoService.getLots())..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final currentLot = await _mongoService.getCurrentLotForFarm(widget.farm.name);
    final numbers = <String>{...lots.map((l) => l.number), if (currentLot != null) currentLot}.toList();
    if (!mounted) return;
    setState(() {
      _lotNumbers = numbers;
      _selectedLot = currentLot;
      _loadingLots = false;
    });
    if (_selectedLot != null) _loadExisting();
  }

  Future<void> _onLotSelected(String? lot) async {
    setState(() {
      _selectedLot = lot;
      _existingCumul = null;
    });
    await _loadExisting();
  }

  Future<void> _loadExisting() async {
    if (_selectedLot == null || _selectedLot!.trim().isEmpty) return;
    final existing = await _mongoService.getLotFeedCumul(widget.farm.name, _selectedLot!.trim());
    if (!mounted) return;
    setState(() => _existingCumul = existing);
  }

  Map<String, List<RoomFeedCumul>> get _rowsByRoom {
    final map = <String, List<RoomFeedCumul>>{};
    for (final r in _existingCumul?.rooms ?? const <RoomFeedCumul>[]) {
      map.putIfAbsent(r.roomName, () => []).add(r);
    }
    return map;
  }

  Future<void> _openAddDialog() async {
    if (_selectedLot == null || _selectedLot!.trim().isEmpty) return;
    String? room = widget.farm.rooms.isNotEmpty ? widget.farm.rooms.first : null;
    Formula? formula = _formulas.isNotEmpty ? _formulas.first : null;
    final femaleController = TextEditingController();
    final maleController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('Définir la valeur de départ', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                initialValue: room,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Salle', border: OutlineInputBorder()),
                items: [for (final r in widget.farm.rooms) DropdownMenuItem(value: r, child: Text(r))],
                onChanged: (v) => setDialogState(() => room = v),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<Formula>(
                initialValue: formula,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Aliment', border: OutlineInputBorder()),
                items: [for (final f in _formulas) DropdownMenuItem(value: f, child: Text(f.name))],
                onChanged: (v) => setDialogState(() => formula = v),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: femaleController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Femelles (kg)', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: maleController,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: const InputDecoration(labelText: 'Mâles (kg)', border: OutlineInputBorder()),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Annuler')),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: DailyReportColors.purple600, foregroundColor: Colors.white),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Enregistrer'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || room == null || formula == null || !mounted) return;
    // La saisie REMPLACE la valeur existante : 0 est une valeur valide, seul un champ vide
    // des deux côtés est ignoré.
    if (femaleController.text.trim().isEmpty && maleController.text.trim().isEmpty) return;
    final femaleKg = double.tryParse(femaleController.text.replaceAll(',', '.')) ?? 0;
    final maleKg = double.tryParse(maleController.text.replaceAll(',', '.')) ?? 0;

    final result = await _mongoService.addLotFeedCumul(
      farmName: widget.farm.name,
      lotNumber: _selectedLot!.trim(),
      roomName: room!,
      formulaId: formula!.id ?? '',
      formulaName: formula!.name,
      femaleKg: femaleKg,
      maleKg: maleKg,
    );
    if (!mounted) return;
    if (result.error != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result.error!)));
      return;
    }
    setState(() => _existingCumul = result.cumul);
  }

  @override
  Widget build(BuildContext context) {
    final rowsByRoom = _rowsByRoom;
    return Scaffold(
      backgroundColor: DailyReportColors.surface,
      appBar: dailyReportAppBar(widget.farm.name, subtitle: 'Cumul aliment — valeur de départ'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DailyReportCard(children: [
            _loadingLots
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Center(child: CircularProgressIndicator(strokeWidth: 2, color: DailyReportColors.purple600)),
                  )
                : DropdownButtonFormField<String>(
                    initialValue: _selectedLot,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Numéro de lot', border: OutlineInputBorder()),
                    hint: const Text('Choisir un lot'),
                    items: [
                      for (final n in _lotNumbers) DropdownMenuItem(value: n, child: Text(n)),
                    ],
                    onChanged: _onLotSelected,
                  ),
          ]),
          if (_selectedLot != null) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => FarmFeedCumulHistoryScreen(farmName: widget.farm.name, lotNumber: _selectedLot!.trim()),
                ),
              ),
              icon: const Icon(Icons.history_rounded, size: 18),
              label: const Text("Voir l'historique"),
              style: OutlinedButton.styleFrom(
                foregroundColor: DailyReportColors.purple600,
                side: const BorderSide(color: DailyReportColors.purple600),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                minimumSize: const Size(double.infinity, 42),
              ),
            ),
          ],
          const SizedBox(height: 18),
          const DailyReportSectionLabel('Valeurs de départ — par salle', icon: Icons.grain_rounded),
          if (rowsByRoom.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: Text("Aucune valeur de départ enregistrée pour ce lot.", style: TextStyle(color: Colors.grey.shade500)),
              ),
            )
          else
            for (final room in rowsByRoom.keys) _roomCard(room, rowsByRoom[room]!),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _selectedLot == null ? null : _openAddDialog,
            icon: const Icon(Icons.add_rounded, size: 18),
            label: const Text('Définir une valeur de départ'),
            style: OutlinedButton.styleFrom(
              foregroundColor: DailyReportColors.purple600,
              side: const BorderSide(color: DailyReportColors.purple600),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              minimumSize: const Size(double.infinity, 46),
            ),
          ),
        ],
      ),
    );
  }

  Widget _roomCard(String room, List<RoomFeedCumul> rows) {
    return DailyReportCard(
      margin: const EdgeInsets.only(bottom: 10),
      children: [
        Row(
          children: [
            const Icon(Icons.meeting_room_outlined, size: 18, color: DailyReportColors.purple600),
            const SizedBox(width: 8),
            Text(room, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final r in rows)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(color: DailyReportColors.purple600.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(8)),
                child: Text(
                  '${r.formulaName ?? 'Aliment non renseigné'} · F ${r.femaleKg} kg · M ${r.maleKg} kg',
                  style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: DailyReportColors.purple600),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Œufs
// ---------------------------------------------------------------------------

class _EggCumulTab extends StatefulWidget {
  const _EggCumulTab();

  @override
  State<_EggCumulTab> createState() => _EggCumulTabState();
}

class _EggCumulTabState extends State<_EggCumulTab> {
  final MongoService _mongoService = MongoService();
  List<Farm> _farms = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final farms = List.of(await _mongoService.getFarms())
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (!mounted) return;
    setState(() {
      _farms = farms;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return _loading
        ? const Center(child: CircularProgressIndicator(color: DailyReportColors.green700))
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const DailyReportSectionLabel('Par ferme'),
                if (_farms.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 30),
                    child: Center(child: Text('Aucun bâtiment trouvé.', style: TextStyle(color: Colors.grey.shade500))),
                  )
                else
                  DailyReportFarmGrid(children: [for (final f in _farms) _farmCard(f)]),
              ],
            ),
          );
  }

  Widget _farmCard(Farm f) {
    return DailyReportFarmGridCard(
      title: f.name,
      accentColor: DailyReportColors.purple600,
      onTap: () async {
        await Navigator.push(context, MaterialPageRoute(builder: (_) => AdminEggCumulEditScreen(farm: f)));
        _load();
      },
    );
  }
}

const _newLotSentinel = '__new_lot__';
const _kEggFields = ['oac', 'po', 'dj', 'cas', 'sal'];
const _kEggFieldLabels = {'oac': 'OAC', 'po': 'PO', 'dj': 'DJ', 'cas': 'CAS', 'sal': 'SAL'};

/// Cumul d'œufs de départ pour une ferme + un lot, salle par salle : les champs sont
/// préremplis avec le cumul actuel et représentent la valeur TOTALE voulue — l'enregistrement
/// REMPLACE le cumul de la salle (l'ancienne valeur reste dans l'historique).
class AdminEggCumulEditScreen extends StatefulWidget {
  final Farm farm;

  const AdminEggCumulEditScreen({super.key, required this.farm});

  @override
  State<AdminEggCumulEditScreen> createState() => _AdminEggCumulEditScreenState();
}

class _AdminEggCumulEditScreenState extends State<AdminEggCumulEditScreen> {
  final MongoService _mongoService = MongoService();
  List<String> _lotNumbers = [];
  String? _selectedLot;
  bool _loadingLots = true;
  final Map<String, Map<String, TextEditingController>> _controllers = {};
  bool _saving = false;
  String? _message;
  bool _success = false;
  LotEggCumul? _existingCumul;

  @override
  void initState() {
    super.initState();
    for (final room in widget.farm.rooms) {
      _controllers[room] = {for (final f in _kEggFields) f: TextEditingController(text: '0')};
    }
    _loadLots();
  }

  Future<void> _loadLots() async {
    final lots = List.of(await _mongoService.getLots())..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final currentLot = await _mongoService.getCurrentLotForFarm(widget.farm.name);
    final numbers = <String>{...lots.map((l) => l.number), if (currentLot != null) currentLot}.toList();
    if (!mounted) return;
    setState(() {
      _lotNumbers = numbers;
      _selectedLot = currentLot;
      _loadingLots = false;
    });
    if (_selectedLot != null) _loadExisting();
  }

  @override
  void dispose() {
    for (final fields in _controllers.values) {
      for (final c in fields.values) {
        c.dispose();
      }
    }
    super.dispose();
  }

  /// Préremplit les champs avec le cumul actuel (0 si aucun cumul chargé).
  void _resetControllers() {
    for (final room in widget.farm.rooms) {
      for (final f in _kEggFields) {
        _controllers[room]![f]!.text = '${_currentFor(room, f)}';
      }
    }
  }

  Future<void> _onLotSelected(String? lot) async {
    if (lot == _newLotSentinel) {
      await _createNewLot();
      return;
    }
    setState(() {
      _selectedLot = lot;
      _existingCumul = null;
      _resetControllers();
      _message = null;
    });
    await _loadExisting();
  }

  Future<void> _createNewLot() async {
    final controller = TextEditingController();
    final number = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Text('Numéro de lot'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Numéro de lot (ex : LOT 24)', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Annuler')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: DailyReportColors.purple600, foregroundColor: Colors.white),
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Choisir'),
          ),
        ],
      ),
    );
    if (number == null || number.isEmpty) return;
    setState(() {
      if (!_lotNumbers.contains(number)) _lotNumbers = [number, ..._lotNumbers];
      _selectedLot = number;
      _existingCumul = null;
      _resetControllers();
      _message = null;
    });
    await _loadExisting();
  }

  Future<void> _loadExisting() async {
    if (_selectedLot == null || _selectedLot!.trim().isEmpty) return;
    final existing = await _mongoService.getLotEggCumul(widget.farm.name, _selectedLot!.trim());
    if (!mounted) return;
    setState(() {
      _existingCumul = existing;
      _resetControllers();
      _message = existing == null ? "Aucun cumul enregistré pour ce lot — première saisie." : null;
    });
  }

  int _currentFor(String room, String field) {
    RoomEggCumul? r;
    for (final candidate in _existingCumul?.rooms ?? const <RoomEggCumul>[]) {
      if (candidate.roomName == room) {
        r = candidate;
        break;
      }
    }
    if (r == null) return 0;
    switch (field) {
      case 'oac':
        return r.oac;
      case 'po':
        return r.po;
      case 'dj':
        return r.dj;
      case 'cas':
        return r.cas;
      default:
        return r.sal;
    }
  }

  Future<void> _save() async {
    if (_selectedLot == null || _selectedLot!.trim().isEmpty) {
      setState(() {
        _message = 'Choisissez un numéro de lot.';
        _success = false;
      });
      return;
    }
    final entries = <MapEntry<String, Map<String, int>>>[];
    for (final room in widget.farm.rooms) {
      final values = {
        for (final f in _kEggFields) f: int.tryParse(_controllers[room]![f]!.text) ?? 0,
      };
      // Seules les salles dont au moins une valeur diffère du cumul actuel sont envoyées.
      if (_kEggFields.any((f) => values[f] != _currentFor(room, f))) entries.add(MapEntry(room, values));
    }
    if (entries.isEmpty) {
      setState(() {
        _message = 'Aucune modification à enregistrer.';
        _success = false;
      });
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    String? error;
    for (final e in entries) {
      final result = await _mongoService.addLotEggCumul(
        farmName: widget.farm.name,
        lotNumber: _selectedLot!.trim(),
        roomName: e.key,
        oac: e.value['oac']!,
        po: e.value['po']!,
        dj: e.value['dj']!,
        cas: e.value['cas']!,
        sal: e.value['sal']!,
      );
      if (result.error != null) {
        error = result.error;
        break;
      }
      _existingCumul = result.cumul;
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _success = error == null;
      _message = error ?? 'Cumul mis à jour.';
      if (error == null) _resetControllers();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DailyReportColors.surface,
      appBar: dailyReportAppBar(widget.farm.name, subtitle: "Cumul œufs de départ"),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DailyReportCard(children: [
            _loadingLots
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Center(child: CircularProgressIndicator(strokeWidth: 2, color: DailyReportColors.purple600)),
                  )
                : DropdownButtonFormField<String>(
                    initialValue: _selectedLot,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Numéro de lot', border: OutlineInputBorder()),
                    hint: const Text('Choisir un lot'),
                    items: [
                      ..._lotNumbers.map((n) => DropdownMenuItem(value: n, child: Text(n))),
                      const DropdownMenuItem(
                        value: _newLotSentinel,
                        child: Row(
                          children: [
                            Icon(Icons.add_circle_outline, size: 17, color: DailyReportColors.purple600),
                            SizedBox(width: 6),
                            Text('Nouveau numéro de lot…', style: TextStyle(color: DailyReportColors.purple600, fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                    ],
                    onChanged: _onLotSelected,
                  ),
          ]),
          if (_selectedLot != null) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => LotEggCumulHistoryScreen(farmName: widget.farm.name, lotNumber: _selectedLot!.trim()),
                ),
              ),
              icon: const Icon(Icons.history_rounded, size: 18),
              label: const Text("Voir l'historique du cumul"),
              style: OutlinedButton.styleFrom(
                foregroundColor: DailyReportColors.purple600,
                side: const BorderSide(color: DailyReportColors.purple600),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                minimumSize: const Size(double.infinity, 42),
              ),
            ),
          ],
          const SizedBox(height: 18),
          const DailyReportSectionLabel('Cumul de départ — par salle', icon: Icons.edit_outlined),
          for (final room in widget.farm.rooms) _roomCard(room),
          if (_message != null)
            Container(
              margin: const EdgeInsets.only(top: 4, bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _success ? DailyReportColors.green100 : DailyReportColors.yellow100,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                _message!,
                style: TextStyle(color: _success ? DailyReportColors.green900 : DailyReportColors.yellow600, fontWeight: FontWeight.w600, fontSize: 12.5),
              ),
            ),
          Container(
            width: double.infinity,
            height: 52,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(colors: [DailyReportColors.purple600, DailyReportColors.purple600.withValues(alpha: 0.75)]),
              boxShadow: [
                BoxShadow(color: DailyReportColors.purple600.withValues(alpha: 0.32), blurRadius: 12, offset: const Offset(0, 5)),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: _saving ? null : _save,
                child: Center(
                  child: _saving
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Text('Enregistrer le cumul', style: TextStyle(fontWeight: FontWeight.w800, color: Colors.white, fontSize: 15)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _roomCard(String room) {
    return DailyReportCard(
      children: [
        Row(
          children: [
            const Icon(Icons.meeting_room_outlined, size: 18, color: DailyReportColors.purple600),
            const SizedBox(width: 8),
            Text(room, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Cumul enregistré : ${_kEggFields.map((f) => '${_kEggFieldLabels[f]} ${_currentFor(room, f)}').join(' · ')}',
          style: TextStyle(color: Colors.grey.shade500, fontSize: 11),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final f in _kEggFields)
              SizedBox(
                width: 90,
                child: TextField(
                  controller: _controllers[room]![f],
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: _kEggFieldLabels[f], isDense: true, border: const OutlineInputBorder()),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Mortalité (par salle et par sexe — cet écran ne gère que la valeur de départ, incrémentée
// ensuite automatiquement par les rapports validés)
// ---------------------------------------------------------------------------

class _MortalityCumulTab extends StatefulWidget {
  const _MortalityCumulTab();

  @override
  State<_MortalityCumulTab> createState() => _MortalityCumulTabState();
}

class _MortalityCumulTabState extends State<_MortalityCumulTab> {
  final MongoService _mongoService = MongoService();
  List<Farm> _farms = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final farms = List.of(await _mongoService.getFarms())
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (!mounted) return;
    setState(() {
      _farms = farms;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return _loading
        ? const Center(child: CircularProgressIndicator(color: DailyReportColors.green700))
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(color: Colors.red.shade600.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(10)),
                  child: Text(
                    "Le cumul de mortalité (par salle et par sexe) s'incrémente automatiquement à "
                    "chaque rapport journalier validé. Ici, on ne saisit que la valeur de DÉPART "
                    "(avant le suivi dans l'appli) : une nouvelle saisie REMPLACE la valeur existante.",
                    style: TextStyle(fontSize: 12, color: Colors.red.shade700, fontWeight: FontWeight.w600),
                  ),
                ),
                const DailyReportSectionLabel('Par ferme'),
                if (_farms.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 30),
                    child: Center(child: Text('Aucun bâtiment trouvé.', style: TextStyle(color: Colors.grey.shade500))),
                  )
                else
                  DailyReportFarmGrid(children: [for (final f in _farms) _farmCard(f)]),
              ],
            ),
          );
  }

  Widget _farmCard(Farm f) {
    return DailyReportFarmGridCard(
      title: f.name,
      accentColor: Colors.red.shade600,
      onTap: () async {
        await Navigator.push(context, MaterialPageRoute(builder: (_) => AdminMortalityCumulEditScreen(farm: f)));
        _load();
      },
    );
  }
}

/// Saisie de la valeur de DÉPART du cumul de mortalité — pour une ferme + un lot, par salle
/// et par sexe. Les champs sont préremplis avec la valeur actuelle et représentent la valeur
/// TOTALE voulue : l'enregistrement REMPLACE la valeur de la salle.
class AdminMortalityCumulEditScreen extends StatefulWidget {
  final Farm farm;

  const AdminMortalityCumulEditScreen({super.key, required this.farm});

  @override
  State<AdminMortalityCumulEditScreen> createState() => _AdminMortalityCumulEditScreenState();
}

class _AdminMortalityCumulEditScreenState extends State<AdminMortalityCumulEditScreen> {
  final MongoService _mongoService = MongoService();
  List<String> _lotNumbers = [];
  String? _selectedLot;
  bool _loadingLots = true;
  final Map<String, Map<String, TextEditingController>> _controllers = {};
  bool _saving = false;
  String? _message;
  bool _success = false;
  LotMortalityCumul? _existingCumul;

  @override
  void initState() {
    super.initState();
    for (final room in widget.farm.rooms) {
      _controllers[room] = {'femaleCount': TextEditingController(text: '0'), 'maleCount': TextEditingController(text: '0')};
    }
    _loadLots();
  }

  Future<void> _loadLots() async {
    final lots = List.of(await _mongoService.getLots())..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final currentLot = await _mongoService.getCurrentLotForFarm(widget.farm.name);
    final numbers = <String>{...lots.map((l) => l.number), if (currentLot != null) currentLot}.toList();
    if (!mounted) return;
    setState(() {
      _lotNumbers = numbers;
      _selectedLot = currentLot;
      _loadingLots = false;
    });
    if (_selectedLot != null) _loadExisting();
  }

  @override
  void dispose() {
    for (final fields in _controllers.values) {
      for (final c in fields.values) {
        c.dispose();
      }
    }
    super.dispose();
  }

  /// Préremplit les champs avec la valeur de départ actuelle (0 si aucune chargée).
  void _resetControllers() {
    for (final room in widget.farm.rooms) {
      _controllers[room]!['femaleCount']!.text = '${_currentFor(room, 'femaleCount')}';
      _controllers[room]!['maleCount']!.text = '${_currentFor(room, 'maleCount')}';
    }
  }

  Future<void> _onLotSelected(String? lot) async {
    setState(() {
      _selectedLot = lot;
      _existingCumul = null;
      _resetControllers();
      _message = null;
    });
    await _loadExisting();
  }

  Future<void> _loadExisting() async {
    if (_selectedLot == null || _selectedLot!.trim().isEmpty) return;
    final existing = await _mongoService.getLotMortalityCumul(widget.farm.name, _selectedLot!.trim());
    if (!mounted) return;
    setState(() {
      _existingCumul = existing;
      _resetControllers();
      _message = existing == null ? "Aucune valeur de départ enregistrée pour ce lot." : null;
    });
  }

  int _currentFor(String room, String field) {
    for (final r in _existingCumul?.rooms ?? const <RoomHeadcount>[]) {
      if (r.roomName == room) return field == 'femaleCount' ? r.femaleCount : r.maleCount;
    }
    return 0;
  }

  Future<void> _save() async {
    if (_selectedLot == null || _selectedLot!.trim().isEmpty) {
      setState(() {
        _message = 'Choisissez un numéro de lot.';
        _success = false;
      });
      return;
    }
    final entries = <MapEntry<String, Map<String, int>>>[];
    for (final room in widget.farm.rooms) {
      final values = {
        'femaleCount': int.tryParse(_controllers[room]!['femaleCount']!.text) ?? 0,
        'maleCount': int.tryParse(_controllers[room]!['maleCount']!.text) ?? 0,
      };
      // Seules les salles dont une valeur diffère de la valeur actuelle sont envoyées.
      if (values['femaleCount'] != _currentFor(room, 'femaleCount') ||
          values['maleCount'] != _currentFor(room, 'maleCount')) {
        entries.add(MapEntry(room, values));
      }
    }
    if (entries.isEmpty) {
      setState(() {
        _message = 'Aucune modification à enregistrer.';
        _success = false;
      });
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    String? error;
    for (final e in entries) {
      final result = await _mongoService.addLotMortalityCumul(
        farmName: widget.farm.name,
        lotNumber: _selectedLot!.trim(),
        roomName: e.key,
        femaleCount: e.value['femaleCount']!,
        maleCount: e.value['maleCount']!,
      );
      if (result.error != null) {
        error = result.error;
        break;
      }
      _existingCumul = result.cumul;
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _success = error == null;
      _message = error ?? 'Valeur de départ mise à jour.';
      if (error == null) _resetControllers();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DailyReportColors.surface,
      appBar: dailyReportAppBar(widget.farm.name, subtitle: 'Cumul mortalité — valeur de départ'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          DailyReportCard(children: [
            _loadingLots
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Center(child: CircularProgressIndicator(strokeWidth: 2, color: Colors.red)),
                  )
                : DropdownButtonFormField<String>(
                    initialValue: _selectedLot,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Numéro de lot', border: OutlineInputBorder()),
                    hint: const Text('Choisir un lot'),
                    items: [
                      for (final n in _lotNumbers) DropdownMenuItem(value: n, child: Text(n)),
                    ],
                    onChanged: _onLotSelected,
                  ),
          ]),
          if (_selectedLot != null) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => LotMortalityCumulHistoryScreen(farmName: widget.farm.name, lotNumber: _selectedLot!.trim()),
                ),
              ),
              icon: const Icon(Icons.history_rounded, size: 18),
              label: const Text("Voir l'historique"),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.red.shade600,
                side: BorderSide(color: Colors.red.shade600),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                minimumSize: const Size(double.infinity, 42),
              ),
            ),
          ],
          const SizedBox(height: 18),
          const DailyReportSectionLabel('Valeur de départ — par salle', icon: Icons.edit_outlined),
          for (final room in widget.farm.rooms) _roomCard(room),
          if (_message != null)
            Container(
              margin: const EdgeInsets.only(top: 4, bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: _success ? DailyReportColors.green100 : DailyReportColors.yellow100,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                _message!,
                style: TextStyle(color: _success ? DailyReportColors.green900 : DailyReportColors.yellow600, fontWeight: FontWeight.w600, fontSize: 12.5),
              ),
            ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            height: 52,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              gradient: LinearGradient(colors: [Colors.red.shade600, Colors.red.shade400]),
              boxShadow: [
                BoxShadow(color: Colors.red.withValues(alpha: 0.32), blurRadius: 12, offset: const Offset(0, 5)),
              ],
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: _saving ? null : _save,
                child: Center(
                  child: _saving
                      ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Text('Enregistrer', style: TextStyle(fontWeight: FontWeight.w800, color: Colors.white, fontSize: 15)),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _roomCard(String room) {
    return DailyReportCard(
      children: [
        Row(
          children: [
            const Icon(Icons.meeting_room_outlined, size: 18, color: Colors.red),
            const SizedBox(width: 8),
            Text(room, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14)),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Départ actuel : F ${_currentFor(room, 'femaleCount')} · M ${_currentFor(room, 'maleCount')}',
          style: TextStyle(color: Colors.grey.shade500, fontSize: 11),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            SizedBox(
              width: 130,
              child: TextField(
                controller: _controllers[room]!['femaleCount'],
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Femelles', isDense: true, border: OutlineInputBorder()),
              ),
            ),
            SizedBox(
              width: 130,
              child: TextField(
                controller: _controllers[room]!['maleCount'],
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Mâles', isDense: true, border: OutlineInputBorder()),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Sorties de sujets (ventes, réformes…) — par motif et par sexe. Cet écran ne gère que la
// valeur de départ, incrémentée ensuite automatiquement par les rapports journaliers.
// ---------------------------------------------------------------------------

class _ExitCumulTab extends StatefulWidget {
  const _ExitCumulTab();

  @override
  State<_ExitCumulTab> createState() => _ExitCumulTabState();
}

class _ExitCumulTabState extends State<_ExitCumulTab> {
  final MongoService _mongoService = MongoService();
  List<Farm> _farms = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final farms = List.of(await _mongoService.getFarms())
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (!mounted) return;
    setState(() {
      _farms = farms;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return _loading
        ? const Center(child: CircularProgressIndicator(color: DailyReportColors.green700))
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  margin: const EdgeInsets.only(bottom: 14),
                  decoration: BoxDecoration(
                    color: DailyReportColors.yellow100,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    "Le cumul des sorties (par motif et par sexe) s'incrémente automatiquement à "
                    "chaque rapport journalier. Ici, on ne saisit que la valeur de DÉPART (avant "
                    "le suivi dans l'appli) : une nouvelle saisie REMPLACE la valeur existante. "
                    "Les motifs se créent dans Paramètres → Motifs de sortie.",
                    style: TextStyle(fontSize: 12, color: DailyReportColors.yellow600, fontWeight: FontWeight.w600),
                  ),
                ),
                const DailyReportSectionLabel('Par ferme'),
                if (_farms.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 30),
                    child: Center(child: Text('Aucun bâtiment trouvé.', style: TextStyle(color: Colors.grey.shade500))),
                  )
                else
                  DailyReportFarmGrid(children: [for (final f in _farms) _farmCard(f)]),
              ],
            ),
          );
  }

  Widget _farmCard(Farm f) {
    return DailyReportFarmGridCard(
      title: f.name,
      accentColor: DailyReportColors.yellow600,
      onTap: () async {
        await Navigator.push(context, MaterialPageRoute(builder: (_) => AdminExitCumulEditScreen(farm: f)));
        _load();
      },
    );
  }
}

/// Saisie de la valeur de DÉPART du cumul des sorties — pour une ferme + un lot, par motif et
/// par sexe. Les champs sont préremplis avec la valeur actuelle et représentent la valeur
/// TOTALE voulue : l'enregistrement REMPLACE la valeur du motif.
class AdminExitCumulEditScreen extends StatefulWidget {
  final Farm farm;

  const AdminExitCumulEditScreen({super.key, required this.farm});

  @override
  State<AdminExitCumulEditScreen> createState() => _AdminExitCumulEditScreenState();
}

class _AdminExitCumulEditScreenState extends State<AdminExitCumulEditScreen> {
  final MongoService _mongoService = MongoService();
  List<String> _lotNumbers = [];
  String? _selectedLot;
  bool _loading = true;
  List<ExitReason> _reasons = [];
  // Clé = reasonId ; valeur = contrôleurs F/M.
  final Map<String, Map<String, TextEditingController>> _controllers = {};
  bool _saving = false;
  String? _message;
  bool _success = false;
  LotExitCumul? _existingCumul;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final reasons = await _mongoService.getExitReasons();
    final lots = List.of(await _mongoService.getLots())..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    final currentLot = await _mongoService.getCurrentLotForFarm(widget.farm.name);
    final numbers = <String>{...lots.map((l) => l.number), if (currentLot != null) currentLot}.toList();
    if (!mounted) return;
    setState(() {
      _reasons = reasons;
      for (final r in reasons) {
        _controllers[r.id!] = {
          'femaleCount': TextEditingController(text: '0'),
          'maleCount': TextEditingController(text: '0'),
        };
      }
      _lotNumbers = numbers;
      _selectedLot = currentLot;
      _loading = false;
    });
    if (_selectedLot != null) _loadExisting();
  }

  @override
  void dispose() {
    for (final fields in _controllers.values) {
      for (final c in fields.values) {
        c.dispose();
      }
    }
    super.dispose();
  }

  void _resetControllers() {
    for (final r in _reasons) {
      _controllers[r.id!]!['femaleCount']!.text = '${_currentFor(r.id!, 'femaleCount')}';
      _controllers[r.id!]!['maleCount']!.text = '${_currentFor(r.id!, 'maleCount')}';
    }
  }

  Future<void> _onLotSelected(String? lot) async {
    setState(() {
      _selectedLot = lot;
      _existingCumul = null;
      _resetControllers();
      _message = null;
    });
    await _loadExisting();
  }

  Future<void> _loadExisting() async {
    if (_selectedLot == null || _selectedLot!.trim().isEmpty) return;
    final existing = await _mongoService.getLotExitCumul(widget.farm.name, _selectedLot!.trim());
    if (!mounted) return;
    setState(() {
      _existingCumul = existing;
      _resetControllers();
      _message = existing == null ? 'Aucune valeur de départ enregistrée pour ce lot.' : null;
    });
  }

  int _currentFor(String reasonId, String field) {
    for (final r in _existingCumul?.reasons ?? const <ExitCumulRow>[]) {
      if (r.reasonId == reasonId) return field == 'femaleCount' ? r.femaleCount : r.maleCount;
    }
    return 0;
  }

  Future<void> _save() async {
    if (_selectedLot == null || _selectedLot!.trim().isEmpty) {
      setState(() {
        _message = 'Choisissez un numéro de lot.';
        _success = false;
      });
      return;
    }
    final changed = <ExitReason, Map<String, int>>{};
    for (final r in _reasons) {
      final values = {
        'femaleCount': int.tryParse(_controllers[r.id!]!['femaleCount']!.text) ?? 0,
        'maleCount': int.tryParse(_controllers[r.id!]!['maleCount']!.text) ?? 0,
      };
      // Seuls les motifs dont une valeur diffère de la valeur actuelle sont envoyés.
      if (values['femaleCount'] != _currentFor(r.id!, 'femaleCount') ||
          values['maleCount'] != _currentFor(r.id!, 'maleCount')) {
        changed[r] = values;
      }
    }
    if (changed.isEmpty) {
      setState(() {
        _message = 'Aucune modification à enregistrer.';
        _success = false;
      });
      return;
    }
    setState(() {
      _saving = true;
      _message = null;
    });
    String? error;
    for (final e in changed.entries) {
      final result = await _mongoService.addLotExitCumul(
        farmName: widget.farm.name,
        lotNumber: _selectedLot!.trim(),
        reasonId: e.key.id!,
        reasonName: e.key.name,
        femaleCount: e.value['femaleCount']!,
        maleCount: e.value['maleCount']!,
      );
      if (result.error != null) {
        error = result.error;
        break;
      }
      _existingCumul = result.cumul;
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      _success = error == null;
      _message = error ?? 'Valeur de départ mise à jour.';
      if (error == null) _resetControllers();
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DailyReportColors.surface,
      appBar: dailyReportAppBar(widget.farm.name, subtitle: 'Cumul des sorties — valeur de départ'),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: DailyReportColors.green700))
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                DailyReportCard(children: [
                  DropdownButtonFormField<String>(
                    initialValue: _selectedLot,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Numéro de lot', border: OutlineInputBorder()),
                    hint: const Text('Choisir un lot'),
                    items: [for (final n in _lotNumbers) DropdownMenuItem(value: n, child: Text(n))],
                    onChanged: _onLotSelected,
                  ),
                ]),
                const SizedBox(height: 18),
                const DailyReportSectionLabel('Valeur de départ — par motif', icon: Icons.edit_outlined),
                if (_reasons.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Text(
                      'Aucun motif de sortie. Créez-en dans Paramètres → Motifs de sortie.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.grey.shade500),
                    ),
                  )
                else
                  for (final r in _reasons) _reasonCard(r),
                if (_message != null)
                  Container(
                    margin: const EdgeInsets.only(top: 4, bottom: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: _success ? DailyReportColors.green100 : DailyReportColors.yellow100,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      _message!,
                      style: TextStyle(
                        color: _success ? DailyReportColors.green900 : DailyReportColors.yellow600,
                        fontWeight: FontWeight.w600,
                        fontSize: 12.5,
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: DailyReportColors.green700,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    onPressed: _saving || _reasons.isEmpty ? null : _save,
                    child: _saving
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                          )
                        : const Text('Enregistrer', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _reasonCard(ExitReason r) {
    return DailyReportCard(
      children: [
        Row(
          children: [
            Icon(Icons.logout_rounded, size: 18, color: r.isActive ? DailyReportColors.yellow600 : Colors.grey),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                r.isActive ? r.name : '${r.name} (inactif)',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Départ actuel : F ${_currentFor(r.id!, 'femaleCount')} · M ${_currentFor(r.id!, 'maleCount')}',
          style: TextStyle(color: Colors.grey.shade500, fontSize: 11),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final f in const [('femaleCount', 'Femelles'), ('maleCount', 'Mâles')])
              SizedBox(
                width: 130,
                child: TextField(
                  controller: _controllers[r.id!]![f.$1],
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(labelText: f.$2, isDense: true, border: const OutlineInputBorder()),
                ),
              ),
          ],
        ),
      ],
    );
  }
}
