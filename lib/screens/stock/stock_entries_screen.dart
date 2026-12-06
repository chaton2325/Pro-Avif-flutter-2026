import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/stock.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/stock_widgets.dart';

/// Historique des entrées en stock (maquette écran 07) : chaque lot entré, avec reçu par /
/// validé par, filtrable par mois et par catégorie.
class StockEntriesScreen extends StatefulWidget {
  const StockEntriesScreen({super.key});

  @override
  State<StockEntriesScreen> createState() => _StockEntriesScreenState();
}

class _StockEntriesScreenState extends State<StockEntriesScreen> {
  static const _page = 30;
  final _api = StockService.instance;
  final List<StockEntry> _items = [];
  List<StockCategory> _categories = [];
  int _total = 0;
  DateTime? _month = DateTime(DateTime.now().year, DateTime.now().month); // null = tout
  String? _categoryId;
  bool _loaded = false;
  bool _loadingMore = false;
  String? _error;

  String? get _monthParam => _month == null ? null : DateFormat('yyyy-MM').format(_month!);

  @override
  void initState() {
    super.initState();
    _api
        .categories()
        .then((c) {
          if (mounted) setState(() => _categories = c);
        })
        .catchError((_) {});
    _load();
  }

  Future<void> _load() async {
    try {
      final (total, items) = await _api.entries(categoryId: _categoryId, month: _monthParam, limit: _page);
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(items);
        _total = total;
        _loaded = true;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  void _reload() {
    setState(() => _loaded = false);
    _load();
  }

  Future<void> _more() async {
    if (_loadingMore) return; // pas de double chargement
    setState(() => _loadingMore = true);
    try {
      final (total, items) = await _api.entries(
        categoryId: _categoryId,
        month: _monthParam,
        skip: _items.length,
        limit: _page,
      );
      if (mounted) {
        setState(() {
          _items.addAll(items);
          _total = total;
        });
      }
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  void _shiftMonth(int delta) {
    final m = _month ?? DateTime(DateTime.now().year, DateTime.now().month);
    _month = DateTime(m.year, m.month + delta);
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    final monthLabel = _month == null ? 'Toutes les dates' : DateFormat('MMMM yyyy', 'fr_FR').format(_month!);
    return Scaffold(
      backgroundColor: StockColors.surface,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        foregroundColor: StockColors.ink,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Historique des entrées', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            Text('Stock matériel · $monthLabel', style: const TextStyle(fontSize: 12, color: StockColors.muted)),
          ],
        ),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: Row(
              children: [
                IconButton(onPressed: () => _shiftMonth(-1), icon: const Icon(Icons.chevron_left_rounded)),
                Expanded(
                  child: Text(
                    monthLabel,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(onPressed: () => _shiftMonth(1), icon: const Icon(Icons.chevron_right_rounded)),
                TextButton(
                  onPressed: () {
                    _month = _month == null ? DateTime(DateTime.now().year, DateTime.now().month) : null;
                    _reload();
                  },
                  child: Text(_month == null ? 'Ce mois' : 'Tout'),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              children: [
                ChoiceChip(
                  label: const Text('Toutes'),
                  selected: _categoryId == null,
                  selectedColor: StockColors.tealTint,
                  onSelected: (_) {
                    _categoryId = null;
                    _reload();
                  },
                ),
                for (final c in _categories) ...[
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: Text('${c.icon} ${c.name}'),
                    selected: _categoryId == c.id,
                    selectedColor: StockColors.tealTint,
                    onSelected: (_) {
                      _categoryId = c.id;
                      _reload();
                    },
                  ),
                ],
              ],
            ),
          ),
          Expanded(
            child: _error != null
                ? Center(
                    child: Text(_error!, style: const TextStyle(color: Color(0xFF9B1C1C))),
                  )
                : !_loaded
                ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
                : RefreshIndicator(
                    color: StockColors.teal,
                    onRefresh: _load,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                      children: [
                        if (_items.isEmpty)
                          const Padding(
                            padding: EdgeInsets.only(top: 60),
                            child: Text(
                              'Aucune entrée sur cette période.',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: StockColors.muted),
                            ),
                          ),
                        for (final e in _items) _row(e),
                        if (_items.length < _total)
                          Center(
                            child: OutlinedButton.icon(
                              onPressed: _loadingMore ? null : _more,
                              icon: _loadingMore
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(strokeWidth: 2, color: StockColors.teal),
                                    )
                                  : const Icon(Icons.expand_more_rounded),
                              label: Text('Voir plus (${_total - _items.length})'),
                            ),
                          ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _row(StockEntry e) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: StockColors.border),
    ),
    child: ListTile(
      contentPadding: const EdgeInsets.fromLTRB(10, 4, 12, 4),
      leading: StockPhoto(fileId: e.photoFileId, size: 44),
      title: Text(e.itemName, style: const TextStyle(fontWeight: FontWeight.w800)),
      subtitle: Text(
        [
          [
            e.lotNumber == null || e.lotNumber == 'SANS-LOT' ? 'sans n° de lot' : 'lot ${e.lotNumber}',
            '${e.locationType == 'frigo' ? '❄ ' : ''}${e.locationName ?? '?'}',
            if (e.at != null) DateFormat('dd/MM').format(e.at!),
          ].join(' · '),
          [
            if (e.receptionNumber != null) e.receptionNumber!,
            if (e.receivedBy != null) 'reçu par ${e.receivedBy}',
            if (e.validatedBy != null) 'validé par ${e.validatedBy}',
          ].join(' · '),
        ].where((s) => s.isNotEmpty).join('\n'),
        style: const TextStyle(fontSize: 12, color: StockColors.muted, height: 1.35),
      ),
      trailing: Text(
        '+${stockQty(e.quantity)} ${e.unit}',
        style: const TextStyle(fontWeight: FontWeight.w800, color: StockColors.ok),
      ),
    ),
  );
}
