import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/stock.dart';
import '../../services/permission_service.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/stock_exit_sheet.dart' show stockExitReasons;
import '../../widgets/stock_widgets.dart';

/// SORTIES DU STOCK des bâtiments (cassé, périmé, perdu / volé, donné, autre) : période, raison,
/// bâtiment (avec stock.sorties), recherche et tri, au serveur. En haut, le nombre de sorties par
/// raison et le total sorti par matériel ; dessous, le détail jour par jour (qui, combien,
/// pourquoi). Paginé (« Voir plus »). farmId : un seul bâtiment.
class StockExitsHistoryScreen extends StatefulWidget {
  final String? farmId;
  final String? farmName;

  const StockExitsHistoryScreen({super.key, this.farmId, this.farmName});

  @override
  State<StockExitsHistoryScreen> createState() => _StockExitsHistoryScreenState();
}

enum _Period { today, week, month, all, custom }

class _StockExitsHistoryScreenState extends State<StockExitsHistoryScreen> {
  static const _page = 50;
  static const _red = Color(0xFF9B1C1C);
  final _api = StockService.instance;
  final _search = TextEditingController();
  Timer? _debounce;
  _Period _period = _Period.month;
  DateTimeRange? _range;
  String? _farmId;
  String? _reason; // null : toutes les raisons
  bool _oldestFirst = false;
  List<StockSite>? _farms;
  StockExits? _data;
  final List<StockSiteEntry> _entries = [];
  bool _loadingMore = false;
  String? _error;

  bool get _canPickFarm => widget.farmId == null && PermissionService.instance.canSeeExits;

  String? get _fid => widget.farmId ?? _farmId;

  String get _farmTitle =>
      widget.farmName ??
      (_farmId == null
          ? (PermissionService.instance.canSeeExits ? 'Tous les bâtiments' : 'Mes bâtiments')
          : (_farms ?? const <StockSite>[]).where((f) => f.farmId == _farmId).firstOrNull?.farmName ?? '…');

  @override
  void initState() {
    super.initState();
    if (_canPickFarm) {
      _api
          .sites(allFarms: true)
          .then((f) {
            if (mounted) setState(() => _farms = f);
          })
          .catchError((_) {});
    }
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  (DateTime?, DateTime?) get _bounds {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    return switch (_period) {
      _Period.today => (today, today),
      _Period.week => (today.subtract(const Duration(days: 6)), today),
      _Period.month => (today.subtract(const Duration(days: 29)), today),
      _Period.all => (null, null),
      _Period.custom => (_range?.start, _range?.end),
    };
  }

  Future<StockExits> _fetch({int skip = 0}) {
    final (from, to) = _bounds;
    return _api.siteExits(
      farmId: _fid,
      reason: _reason,
      dateFrom: from,
      dateTo: to,
      search: _search.text.trim(),
      oldestFirst: _oldestFirst,
      skip: skip,
      limit: _page,
    );
  }

  Future<void> _load() async {
    try {
      final d = await _fetch();
      if (!mounted) return;
      setState(() {
        _data = d;
        _entries
          ..clear()
          ..addAll(d.entries);
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  void _reload(VoidCallback change) {
    setState(() {
      change();
      _data = null;
    });
    _load();
  }

  Future<void> _more() async {
    if (_loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final d = await _fetch(skip: _entries.length);
      if (mounted) setState(() => _entries.addAll(d.entries));
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _pick(_Period p) async {
    if (p == _Period.custom) {
      final now = DateTime.now();
      final r = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2026),
        lastDate: DateTime(now.year, now.month, now.day),
        initialDateRange: _range,
        helpText: 'Choisir la période',
        saveText: 'Valider',
      );
      if (r == null) return;
      _range = r;
    }
    _reload(() => _period = p);
  }

  void _onSearch() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (mounted) _reload(() {});
    });
    setState(() {});
  }

  String get _periodText {
    final f = DateFormat('dd/MM/yyyy');
    final (from, to) = _bounds;
    if (from == null) return 'Depuis le début';
    return from == to ? 'Le ${f.format(from)}' : 'Du ${f.format(from)} au ${f.format(to!)}';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: StockColors.surface,
      appBar: AppBar(
        backgroundColor: StockColors.tealDark,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Sorties du stock', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            Text(_farmTitle, style: const TextStyle(fontSize: 12, color: Colors.white70)),
          ],
        ),
      ),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: _red),
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton(onPressed: _load, child: const Text('Réessayer')),
                  ],
                ),
              ),
            )
          : RefreshIndicator(color: StockColors.teal, onRefresh: _load, child: _body()),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap, {Color? color}) => ChoiceChip(
    label: Text(label),
    selected: selected,
    showCheckmark: false,
    selectedColor: color == null ? StockColors.tealTint : const Color(0xFFFBE9E9),
    labelStyle: TextStyle(
      fontWeight: FontWeight.w700,
      color: selected ? (color ?? StockColors.tealDark) : StockColors.ink,
    ),
    onSelected: (_) => onTap(),
  );

  Widget _body() {
    final d = _data;
    final counts = d?.reasons ?? const <String, int>{};
    final all = counts.values.fold<int>(0, (a, b) => a + b);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (final (p, label) in [
              (_Period.today, "Aujourd'hui"),
              (_Period.week, '7 jours'),
              (_Period.month, '30 jours'),
              (_Period.all, 'Tout'),
              (_Period.custom, 'Choisir…'),
            ])
              _chip(label, _period == p, () => _pick(p)),
          ],
        ),
        const SizedBox(height: 6),
        Text(_periodText, style: const TextStyle(fontSize: 12.5, color: StockColors.muted)),
        const SizedBox(height: 10),
        if (_canPickFarm) ...[
          DropdownButtonFormField<String?>(
            initialValue: _farmId,
            isExpanded: true,
            decoration: stockInput('Bâtiment').copyWith(prefixIcon: const Icon(Icons.home_work_outlined)),
            items: [
              const DropdownMenuItem<String?>(value: null, child: Text('Tous les bâtiments')),
              for (final f in _farms ?? const <StockSite>[])
                DropdownMenuItem<String?>(
                  value: f.farmId,
                  child: Text(f.farmName, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (v) {
              if (v != _farmId) _reload(() => _farmId = v);
            },
          ),
          const SizedBox(height: 10),
        ],
        stockSearchField(_search, 'Rechercher un matériel ou un bâtiment', _onSearch),
        const SizedBox(height: 10),
        // Raisons : nombre de sorties de chacune sur la période ; un appui filtre.
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _chip('Toutes ($all)', _reason == null, () => _reload(() => _reason = null), color: _red),
            for (final e in stockExitReasons.entries)
              _chip(
                '${e.value.$1} (${counts[e.key] ?? 0})',
                _reason == e.key,
                () => _reload(() => _reason = _reason == e.key ? null : e.key),
                color: _red,
              ),
          ],
        ),
        const SizedBox(height: 14),
        if (d == null)
          const Padding(
            padding: EdgeInsets.only(top: 40),
            child: Center(child: CircularProgressIndicator(color: StockColors.teal)),
          )
        else if (d.totals.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 40, 16, 0),
            child: Text(
              _search.text.trim().isNotEmpty
                  ? 'Aucune sortie ne correspond à « ${_search.text.trim()} » sur cette période.'
                  : _reason != null
                  ? 'Aucune sortie « ${stockExitReasons[_reason]!.$1} » sur cette période.'
                  : 'Aucune sortie sur cette période.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: StockColors.muted),
            ),
          )
        else ...[
          _title('TOTAL SORTI SUR LA PÉRIODE'),
          for (final t in d.totals) _totalRow(t),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(child: _title('DÉTAIL (${d.total})')),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SegmentedButton<bool>(
                  segments: const [
                    ButtonSegment(value: false, icon: Icon(Icons.arrow_downward_rounded), label: Text('Récent')),
                    ButtonSegment(value: true, icon: Icon(Icons.arrow_upward_rounded), label: Text('Ancien')),
                  ],
                  selected: {_oldestFirst},
                  showSelectedIcon: false,
                  style: SegmentedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    selectedBackgroundColor: StockColors.tealTint,
                    selectedForegroundColor: StockColors.tealDark,
                  ),
                  onSelectionChanged: (v) => _reload(() => _oldestFirst = v.first),
                ),
              ),
            ],
          ),
          ..._detail(_entries),
          if (_entries.length < d.total)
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
                label: Text('Voir plus (${d.total - _entries.length})'),
              ),
            ),
        ],
      ],
    );
  }

  Widget _title(String t) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      t,
      style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, letterSpacing: .6, color: StockColors.muted),
    ),
  );

  Widget _totalRow(StockUsageTotal t) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: StockColors.border),
    ),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(t.itemName, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
              Text(
                [if (_fid == null) '🏠 ${t.farmName}', '${t.count} sortie${t.count > 1 ? 's' : ''}'].join(' · '),
                style: const TextStyle(fontSize: 12, color: StockColors.muted),
              ),
            ],
          ),
        ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              '${stockQty(t.used)} ${t.unit}',
              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: _red),
            ),
            const Text('sorti', style: TextStyle(fontSize: 11.5, color: StockColors.muted)),
          ],
        ),
      ],
    ),
  );

  /// Lignes rangées par jour.
  List<Widget> _detail(List<StockSiteEntry> entries) {
    final day = DateFormat('EEEE d MMMM yyyy', 'fr_FR');
    final hour = DateFormat('HH:mm');
    final out = <Widget>[];
    String? current;
    for (final e in entries) {
      final at = e.at?.toLocal();
      final key = at == null ? '?' : day.format(at);
      if (key != current) {
        current = key;
        out.add(
          Padding(
            padding: const EdgeInsets.only(top: 6, bottom: 6),
            child: Text(
              key[0].toUpperCase() + key.substring(1),
              style: const TextStyle(fontWeight: FontWeight.w800, color: StockColors.ink),
            ),
          ),
        );
      }
      final reason = stockExitReasons[e.reason ?? 'autre'] ?? stockExitReasons['autre']!;
      out.add(
        Container(
          margin: const EdgeInsets.only(bottom: 6),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: StockColors.border),
          ),
          child: Row(
            children: [
              Icon(reason.$2, color: _red, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(e.itemName, style: const TextStyle(fontWeight: FontWeight.w700)),
                    // La remarque contient déjà la raison (« Cassé / abîmé — tombé… »).
                    Text(
                      e.note ?? reason.$1,
                      style: const TextStyle(fontSize: 12.5, color: _red, fontWeight: FontWeight.w600),
                    ),
                    Text(
                      [
                        if (at != null) hour.format(at),
                        e.by,
                        if (_fid == null) e.farmName,
                        if (e.lotNumber != 'SANS-LOT') 'lot ${e.lotNumber}',
                      ].join(' · '),
                      style: const TextStyle(fontSize: 11.5, color: StockColors.muted),
                    ),
                  ],
                ),
              ),
              Text(
                '−${stockQty(e.delta.abs())} ${e.unit}',
                style: const TextStyle(fontWeight: FontWeight.w800, color: _red),
              ),
            ],
          ),
        ),
      );
    }
    return out;
  }
}
