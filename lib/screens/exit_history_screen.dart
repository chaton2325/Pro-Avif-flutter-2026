import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/building_tracking.dart';
import '../models/exit_reason.dart';
import '../services/mongo_service.dart';
import '../utils/daily_report_colors.dart';
import '../widgets/daily_report_widgets.dart';

const _pageSize = 20;

/// Historique paginé des sorties de sujets (ventes, réformes…) d'une ferme — même pattern que
/// RoomTransferHistoryScreen (bouton « Charger plus »). Accessible à l'admin (Suivi bâtiment)
/// et au rédacteur (accueil de sa ferme). Filtrable par motif ; le total en tête porte sur
/// tout l'historique filtré, pas seulement la page chargée.
class ExitHistoryScreen extends StatefulWidget {
  final String farmId;
  final String farmName;
  final String? lotNumber;

  const ExitHistoryScreen({super.key, required this.farmId, required this.farmName, this.lotNumber});

  @override
  State<ExitHistoryScreen> createState() => _ExitHistoryScreenState();
}

class _ExitHistoryScreenState extends State<ExitHistoryScreen> {
  final MongoService _mongoService = MongoService();
  List<ExitHistoryEntry> _entries = [];
  List<ExitReason> _reasons = [];
  String? _reasonId; // null = tous les motifs
  bool _isLoading = true;
  bool _loadingMore = false;
  int _totalCount = 0;
  int _totalFemale = 0;
  int _totalMale = 0;

  bool get _hasMore => _entries.length < _totalCount;

  @override
  void initState() {
    super.initState();
    _mongoService.getExitReasons().then((r) {
      if (mounted) setState(() => _reasons = r);
    });
    _load();
  }

  Future<void> _load() async {
    setState(() => _isLoading = true);
    final result = await _mongoService.getExitsHistory(
      widget.farmId,
      lotNumber: widget.lotNumber,
      reasonId: _reasonId,
      skip: 0,
      limit: _pageSize,
    );
    if (!mounted) return;
    setState(() {
      _entries = result.data;
      _totalCount = result.totalCount;
      _totalFemale = result.totalFemale;
      _totalMale = result.totalMale;
      _isLoading = false;
    });
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    final result = await _mongoService.getExitsHistory(
      widget.farmId,
      lotNumber: widget.lotNumber,
      reasonId: _reasonId,
      skip: _entries.length,
      limit: _pageSize,
    );
    if (!mounted) return;
    setState(() {
      _entries = [..._entries, ...result.data];
      _totalCount = result.totalCount;
      _loadingMore = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DailyReportColors.surface,
      appBar: dailyReportAppBar(
        widget.farmName,
        subtitle: widget.lotNumber != null ? 'Sorties de sujets · Lot ${widget.lotNumber}' : 'Sorties de sujets',
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            if (_reasons.isNotEmpty) ...[
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _reasonChip('Tous', null),
                    for (final r in _reasons) ...[const SizedBox(width: 6), _reasonChip(r.name, r.id)],
                  ],
                ),
              ),
              const SizedBox(height: 12),
            ],
            if (_isLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 60),
                child: Center(child: CircularProgressIndicator(color: DailyReportColors.green700)),
              )
            else if (_entries.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 60),
                child: Center(
                  child: Column(
                    children: [
                      Icon(Icons.logout_rounded, size: 40, color: Colors.grey.shade400),
                      const SizedBox(height: 10),
                      Text('Aucune sortie enregistrée.', style: TextStyle(color: Colors.grey.shade500)),
                    ],
                  ),
                ),
              )
            else ...[
              DailyReportCard(
                accentColor: DailyReportColors.blue600,
                margin: const EdgeInsets.only(bottom: 12),
                children: [
                  Text(
                    'Total sorti : $_totalFemale F · $_totalMale M',
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '$_totalCount ligne${_totalCount > 1 ? "s" : ""}',
                    style: TextStyle(color: Colors.grey.shade500, fontSize: 11.5),
                  ),
                ],
              ),
              for (final e in _entries) _entryCard(e),
              if (_hasMore)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  child: Center(
                    child: _loadingMore
                        ? const CircularProgressIndicator(color: DailyReportColors.green700)
                        : OutlinedButton(
                            onPressed: _loadMore,
                            style: OutlinedButton.styleFrom(
                              foregroundColor: DailyReportColors.green700,
                              side: const BorderSide(color: DailyReportColors.green600),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            ),
                            child: Text('Charger plus (${_totalCount - _entries.length} restants)'),
                          ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _reasonChip(String label, String? id) {
    final selected = _reasonId == id;
    return ChoiceChip(
      label: Text(label, style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700)),
      selected: selected,
      backgroundColor: Colors.white,
      selectedColor: DailyReportColors.blue600,
      labelStyle: TextStyle(color: selected ? Colors.white : Colors.grey.shade700),
      onSelected: (_) {
        if (selected) return;
        setState(() => _reasonId = id);
        _load();
      },
    );
  }

  Widget _entryCard(ExitHistoryEntry e) {
    final date = DateTime.tryParse(e.date);
    final dateStr = date != null ? DateFormat('dd/MM/yyyy').format(date) : e.date;
    final validated = e.status == 'valide';
    return DailyReportCard(
      accentColor: DailyReportColors.blue600,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${e.reasonName} · ${e.roomName}',
                style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 13.5),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(dateStr, style: TextStyle(color: Colors.grey.shade500, fontSize: 11.5)),
          ],
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Text('${e.femaleCount} F · ${e.maleCount} M', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
            if (widget.lotNumber == null && e.lotNumber != null) ...[
              const SizedBox(width: 8),
              Text('· Lot ${e.lotNumber}', style: TextStyle(color: Colors.grey.shade500, fontSize: 11.5)),
            ],
            if (e.performedBy != null) ...[
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  '· ${e.performedBy}',
                  style: TextStyle(color: Colors.grey.shade500, fontSize: 11.5),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
            const Spacer(),
            // Une sortie d'un rapport pas encore validé n'a pas encore baissé l'« effectif en
            // cours » (calculé sur le dernier rapport validé) : on le signale.
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: validated ? DailyReportColors.green100 : DailyReportColors.yellow100,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                validated ? 'Validé' : 'Non validé',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: validated ? DailyReportColors.green700 : DailyReportColors.yellow600,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
