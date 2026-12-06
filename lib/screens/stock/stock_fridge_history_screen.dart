import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/stock.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/fridge_drawing.dart';
import '../../widgets/stock_location_contents.dart';
import '../../widgets/stock_widgets.dart';
import 'stock_fridge_reading_screen.dart';

/// Un frigo ouvert : son CONTENU (articles et lots rangés dedans, onglet par défaut) et
/// l'historique de ses RELEVÉS (maquette écran 20), du plus récent au plus ancien.
class StockFridgeHistoryScreen extends StatefulWidget {
  final Fridge fridge;
  final bool canEnter;
  final bool canMove;

  const StockFridgeHistoryScreen({super.key, required this.fridge, this.canEnter = false, this.canMove = false});

  @override
  State<StockFridgeHistoryScreen> createState() => _StockFridgeHistoryScreenState();
}

class _StockFridgeHistoryScreenState extends State<StockFridgeHistoryScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this)
    ..addListener(() {
      if (mounted) setState(() {}); // bouton « Nouveau relevé » seulement sur l'onglet Relevés
    });
  static const _page = 30;
  final _api = StockService.instance;
  final List<FridgeReading> _items = [];
  int _total = 0;
  int _out7 = 0;
  bool _loaded = false;
  bool _loadingMore = false;
  String? _error;

  Fridge get _f => widget.fridge;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final (total, out7, items) = await _api.fridgeReadings(_f.id, limit: _page);
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(items);
        _total = total;
        _out7 = out7;
        _loaded = true;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _more() async {
    if (_loadingMore) return; // pas de double chargement
    setState(() => _loadingMore = true);
    try {
      final (total, _, items) = await _api.fridgeReadings(_f.id, skip: _items.length, limit: _page);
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

  Future<void> _newReading() async {
    final today = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final todayReading = _items.where((r) => r.date == today).firstOrNull;
    final fridge = Fridge(
      location: _f.location,
      lotsCount: _f.lotsCount,
      toCheckCount: _f.toCheckCount,
      day: todayReading,
    );
    final out = await Navigator.push<List<String>>(
      context,
      MaterialPageRoute(
        builder: (_) => StockFridgeReadingScreen(date: DateTime.now(), fridges: [fridge]),
      ),
    );
    if (out == null || !mounted) return;
    stockSnack(
      context,
      out.isEmpty ? 'Relevé enregistré' : 'Relevé enregistré : hors plage, vaccins à vérifier',
      ok: out.isEmpty,
    );
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final last = _items.firstOrNull;
    return Scaffold(
      backgroundColor: StockColors.surface,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        foregroundColor: StockColors.ink,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('❄ ${_f.name}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            Text(
              'plage ${stockQty(_f.tempMin)} – ${stockQty(_f.tempMax)} °C · relevé à ${fridgeHour(_f.hour)}',
              style: const TextStyle(fontSize: 12, color: StockColors.muted),
            ),
          ],
        ),
        bottom: TabBar(
          controller: _tabs,
          labelColor: StockColors.tealDark,
          unselectedLabelColor: StockColors.muted,
          indicatorColor: StockColors.teal,
          labelStyle: const TextStyle(fontWeight: FontWeight.w700),
          tabs: [
            Tab(text: _f.lotsCount > 0 ? 'Contenu (${_f.lotsCount} lots)' : 'Contenu'),
            Tab(text: _loaded ? 'Relevés ($_total)' : 'Relevés'),
          ],
        ),
      ),
      floatingActionButton: widget.canEnter && _tabs.index == 1
          ? FloatingActionButton.extended(
              backgroundColor: StockColors.teal,
              foregroundColor: Colors.white,
              onPressed: _newReading,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Nouveau relevé'),
            )
          : null,
      body: TabBarView(
        controller: _tabs,
        children: [
          StockLocationContents(
            locationId: _f.id,
            locationName: _f.name,
            canMove: widget.canMove,
            emptyText: 'Ce frigo est vide.',
          ),
          _readingsTab(last),
        ],
      ),
    );
  }

  Widget _readingsTab(FridgeReading? last) {
    return _error != null
        ? Center(
            child: Text(_error!, style: const TextStyle(color: Color(0xFF9B1C1C))),
          )
        : !_loaded
        ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
        : RefreshIndicator(
            color: StockColors.teal,
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 96),
              children: [
                Row(
                  children: [
                    _kpi(
                      last == null ? '–' : '${stockQty1(last.temperature)} °C',
                      'Dernier relevé',
                      warn: last != null && !last.ok,
                    ),
                    const SizedBox(width: 8),
                    _kpi(last?.humidity == null ? '–' : '${stockQty1(last!.humidity!)} %', 'Humidité'),
                    const SizedBox(width: 8),
                    _kpi('$_out7', 'Hors plage (7 j)', warn: _out7 > 0),
                  ],
                ),
                const SizedBox(height: 14),
                if (_items.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(top: 40),
                    child: Text(
                      'Aucun relevé pour ce frigo.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: StockColors.muted),
                    ),
                  )
                else
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: StockColors.border),
                    ),
                    child: Column(
                      children: [
                        _row(const ['Date', 'Relevé par', '°C', 'Hum.'], header: true),
                        for (final r in _items) _readingRow(r),
                      ],
                    ),
                  ),
                if (_items.length < _total)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Center(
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
                  ),
              ],
            ),
          );
  }

  Widget _kpi(String value, String label, {bool warn = false}) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      decoration: BoxDecoration(
        color: warn ? StockColors.warnTint : Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: warn ? const Color(0xFFF1D28F) : StockColors.border),
      ),
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w800,
              color: warn ? StockColors.warn : StockColors.ink,
            ),
          ),
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 11, color: StockColors.muted),
          ),
        ],
      ),
    ),
  );

  Widget _row(List<String> cells, {bool header = false, Color? color, VoidCallback? onTap}) => InkWell(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: StockColors.border)),
      ),
      child: Row(
        children: [
          for (var i = 0; i < cells.length; i++)
            Expanded(
              flex: i == 1 ? 3 : 2,
              child: Text(
                cells[i],
                textAlign: i >= 2 ? TextAlign.right : TextAlign.left,
                style: TextStyle(
                  fontSize: header ? 11.5 : 13.5,
                  fontWeight: header || i == 2 ? FontWeight.w800 : FontWeight.w500,
                  color: header ? StockColors.muted : (i == 2 && color != null ? color : StockColors.ink),
                ),
              ),
            ),
        ],
      ),
    ),
  );

  Widget _readingRow(FridgeReading r) {
    final d = DateTime.tryParse(r.date);
    return _row(
      [
        d == null ? r.date : DateFormat('dd/MM').format(d),
        r.corrections > 0 ? '${r.by} (corrigé)' : r.by,
        stockQty1(r.temperature),
        r.humidity == null ? '–' : stockQty1(r.humidity!),
      ],
      color: r.ok ? StockColors.ok : StockColors.warn,
      onTap: () => _openReading(r),
    );
  }

  /// Détail d'un relevé : toutes ses versions (saisie d'origine et corrections, avec qui et
  /// quand), et la possibilité de le corriger encore.
  Future<void> _openReading(FridgeReading r) async {
    final fmt = DateFormat("dd/MM/yyyy 'à' HH:mm");
    final versions = r.versions;
    final day = DateTime.tryParse(r.date);
    final correct = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: StockColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * .8),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Relevé du ${day == null ? r.date : DateFormat('dd/MM/yyyy').format(day)} · ${fridgeHour(r.hour)}',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
                Text(
                  r.corrections == 0 ? 'Jamais corrigé' : 'Corrigé ${r.corrections} fois',
                  style: const TextStyle(fontSize: 12.5, color: StockColors.muted),
                ),
                const SizedBox(height: 12),
                for (var i = 0; i < versions.length; i++) _versionTile(versions[i], fmt, i, versions.length),
                if (widget.canEnter) ...[
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: StockColors.teal,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    onPressed: () => Navigator.pop(ctx, true),
                    icon: const Icon(Icons.edit_rounded),
                    label: const Text('Corriger ce relevé'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
    if (correct != true || !mounted || day == null) return;
    final fridge = Fridge(location: _f.location, lotsCount: _f.lotsCount, toCheckCount: _f.toCheckCount, day: r);
    final out = await Navigator.push<List<String>>(
      context,
      MaterialPageRoute(
        builder: (_) => StockFridgeReadingScreen(date: day, fridges: [fridge]),
      ),
    );
    if (out == null || !mounted) return;
    stockSnack(
      context,
      out.isEmpty ? 'Relevé corrigé' : 'Relevé corrigé : hors plage, vaccins à vérifier',
      ok: out.isEmpty,
    );
    _load();
  }

  Widget _versionTile(FridgeReadingVersion v, DateFormat fmt, int index, int count) {
    final label = index == 0 && count > 1
        ? 'Version actuelle'
        : index == count - 1
        ? "Saisie d'origine"
        : 'Correction remplacée';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: index == 0 ? Colors.white : const Color(0xFFF7F9FA),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: index == 0 ? StockColors.teal : StockColors.border),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: StockColors.muted),
                ),
                const SizedBox(height: 2),
                Text(
                  '${v.by.isEmpty ? '?' : v.by}${v.at == null ? '' : ' · le ${fmt.format(v.at!)}'}',
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${stockQty1(v.temperature)} °C',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                  color: v.status == 'ok' ? StockColors.ok : StockColors.warn,
                  decoration: index == 0 ? null : TextDecoration.lineThrough,
                ),
              ),
              Text(
                v.humidity == null ? '💧 –' : '💧 ${stockQty1(v.humidity!)} %',
                style: const TextStyle(fontSize: 12, color: StockColors.muted),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
