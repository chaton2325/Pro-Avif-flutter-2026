import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/stock.dart';
import '../../services/permission_service.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/stock_widgets.dart';

/// Historique de ce qui a déjà été utilisé dans les bâtiments : en haut, le total par matériel
/// (et par bâtiment) sur la période choisie ; dessous, le détail jour par jour — « Utilisé »,
/// « Terminé », « Mis en utilisation » — avec qui, quand, combien. farmId : un seul bâtiment ;
/// sinon tous ceux que le compte peut voir.
class StockUsageHistoryScreen extends StatefulWidget {
  final String? farmId;
  final String? farmName;

  const StockUsageHistoryScreen({super.key, this.farmId, this.farmName});

  @override
  State<StockUsageHistoryScreen> createState() => _StockUsageHistoryScreenState();
}

enum _Period { today, week, month, all, custom }

class _StockUsageHistoryScreenState extends State<StockUsageHistoryScreen> {
  static const _page = 50;
  static const _orange = Color(0xFF9A5B00);
  final _api = StockService.instance;
  final _search = TextEditingController();
  Timer? _debounce;
  _Period _period = _Period.month;
  DateTimeRange? _range;
  String? _farmId; // filtre bâtiment (admin)
  bool _oldestFirst = false; // tri par date du détail
  List<StockSite>? _farms;

  /// L'admin (ou stock.utilisations) choisit le bâtiment (quand l'écran n'est pas déjà celui d'un bâtiment).
  bool get _canPickFarm => widget.farmId == null && PermissionService.instance.canSeeUsage;

  String? get _fid => widget.farmId ?? _farmId;

  String get _farmTitle =>
      widget.farmName ??
      (_farmId == null
          ? 'Tous les bâtiments'
          : (_farms ?? const <StockSite>[]).where((f) => f.farmId == _farmId).firstOrNull?.farmName ?? '…');
  StockUsage? _data;
  final List<StockSiteEntry> _entries = [];
  bool _loadingMore = false;
  String? _error;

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

  Future<void> _load() async {
    final (from, to) = _bounds;
    try {
      final d = await _api.siteUsage(
        farmId: _fid,
        dateFrom: from,
        dateTo: to,
        search: _search.text.trim(),
        oldestFirst: _oldestFirst,
        limit: _page,
      );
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

  Future<void> _more() async {
    if (_loadingMore) return;
    final (from, to) = _bounds;
    setState(() => _loadingMore = true);
    try {
      final d = await _api.siteUsage(
        farmId: _fid,
        dateFrom: from,
        dateTo: to,
        search: _search.text.trim(),
        oldestFirst: _oldestFirst,
        skip: _entries.length,
        limit: _page,
      );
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
    setState(() {
      _period = p;
      _data = null;
    });
    _load();
  }

  void _onSearch() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 400), () {
      if (!mounted) return;
      setState(() => _data = null);
      _load();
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
            const Text('Déjà utilisé', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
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
                      style: const TextStyle(color: Color(0xFF9B1C1C)),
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

  Widget _body() {
    final d = _data;
    final totals = d?.totals ?? const <StockUsageTotal>[];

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
              ChoiceChip(
                label: Text(label),
                selected: _period == p,
                showCheckmark: false,
                selectedColor: StockColors.tealTint,
                labelStyle: TextStyle(
                  fontWeight: FontWeight.w700,
                  color: _period == p ? StockColors.tealDark : StockColors.ink,
                ),
                onSelected: (_) => _pick(p),
              ),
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
              if (v == _farmId) return;
              setState(() {
                _farmId = v;
                _data = null;
              });
              _load();
            },
          ),
          const SizedBox(height: 10),
        ],
        stockSearchField(_search, 'Rechercher un matériel ou un bâtiment', _onSearch),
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
              _search.text.trim().isEmpty
                  ? "Rien n'a été utilisé sur cette période."
                  : 'Rien ne correspond à « ${_search.text.trim()} » sur cette période.',
              textAlign: TextAlign.center,
              style: const TextStyle(color: StockColors.muted),
            ),
          )
        else ...[
          _title('TOTAL UTILISÉ SUR LA PÉRIODE'),
          for (final t in totals) _totalRow(t),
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
                  onSelectionChanged: (v) {
                    setState(() {
                      _oldestFirst = v.first;
                      _data = null;
                    });
                    _load();
                  },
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
                [
                  if (_fid == null) '🏠 ${t.farmName}',
                  if (t.opened > 0) '${stockQty(t.opened)} mis en utilisation',
                ].join(' · '),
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
              style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 17, color: StockColors.tealDark),
            ),
            const Text('utilisé', style: TextStyle(fontSize: 11.5, color: StockColors.muted)),
          ],
        ),
      ],
    ),
  );

  /// Lignes rangées par jour, le plus récent d'abord.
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
      final opened = e.type == 'mise_en_utilisation';
      final color = opened ? _orange : StockColors.tealDark;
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
              Icon(
                switch (e.type) {
                  'mise_en_utilisation' => Icons.play_arrow_rounded,
                  'termine' => Icons.check_circle_outline_rounded,
                  _ => Icons.bolt_rounded,
                },
                color: color,
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${e.label} · ${e.itemName}', style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text(
                      [
                        if (at != null) hour.format(at),
                        e.by,
                        if (_fid == null) e.farmName,
                        if (e.lotNumber != 'SANS-LOT') 'lot ${e.lotNumber}',
                        if (e.note != null && !opened) e.note!,
                      ].join(' · '),
                      style: const TextStyle(fontSize: 11.5, color: StockColors.muted),
                    ),
                  ],
                ),
              ),
              Text(
                opened ? '${stockQty(e.opened)} ouvert' : '−${stockQty(e.delta.abs())} ${e.unit}',
                style: TextStyle(fontWeight: FontWeight.w800, color: color),
              ),
            ],
          ),
        ),
      );
    }
    return out;
  }
}
