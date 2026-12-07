import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/stock.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';

/// Journal de toutes les actions du module (qui a fait quoi, quand), comme le journal de
/// l'usine : filtres par catégorie, action, utilisateur, texte et période, tri au choix et
/// pagination. Les filtres et le tri sont appliqués par le serveur, sur tout l'historique.
class StockJournalScreen extends StatefulWidget {
  const StockJournalScreen({super.key});

  @override
  State<StockJournalScreen> createState() => _StockJournalScreenState();
}

const _actions = {
  'CREATE': ('Création', Color(0xFF1F6B3A), Icons.add_circle_outline),
  'UPDATE': ('Modification', Color(0xFF1E6FB8), Icons.edit_outlined),
  'DELETE': ('Suppression', Color(0xFF9B1C1C), Icons.delete_outline),
};

class _StockJournalScreenState extends State<StockJournalScreen> {
  static const _pageSizes = [20, 50, 100];

  final _userCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  Timer? _debounce;

  String? _type;
  String? _action;
  DateTimeRange? _range;
  String _sort = 'date_desc';
  int _pageSize = 20;
  int _page = 0;

  List<StockJournalEntry>? _items;
  int _total = 0;
  bool _loading = true;
  String? _error;
  int _request = 0; // ignore les réponses d'une ancienne requête

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _userCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  int get _pages => _total == 0 ? 1 : (_total / _pageSize).ceil();

  bool get _filtered =>
      _type != null ||
      _action != null ||
      _range != null ||
      _userCtrl.text.trim().isNotEmpty ||
      _searchCtrl.text.trim().isNotEmpty;

  Future<void> _load() async {
    final req = ++_request;
    setState(() => _loading = true);
    try {
      final (total, items) = await StockService.instance.journal(
        type: _type,
        action: _action,
        user: _userCtrl.text,
        search: _searchCtrl.text,
        from: _range?.start,
        to: _range?.end,
        sort: _sort,
        skip: _page * _pageSize,
        limit: _pageSize,
      );
      if (!mounted || req != _request) return;
      setState(() {
        _total = total;
        _items = items;
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || req != _request) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  /// Tout changement de filtre ou de tri repart de la première page.
  void _reset(VoidCallback change) {
    setState(() {
      change();
      _page = 0;
    });
    _load();
  }

  void _onTextChanged(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 450), () => _reset(() {}));
  }

  void _goTo(int page) {
    if (page < 0 || page >= _pages || page == _page) return;
    setState(() => _page = page);
    _load();
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2024),
      lastDate: DateTime(now.year, now.month, now.day),
      initialDateRange: _range,
      helpText: 'Période du journal',
      saveText: 'Appliquer',
    );
    if (picked != null) _reset(() => _range = picked);
  }

  void _clearAll() {
    _debounce?.cancel();
    _userCtrl.clear();
    _searchCtrl.clear();
    _reset(() {
      _type = null;
      _action = null;
      _range = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: StockColors.surface,
      appBar: AppBar(
        backgroundColor: StockColors.tealDark,
        foregroundColor: Colors.white,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Journal des actions', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            Text('Qui a fait quoi, et quand', style: TextStyle(fontSize: 12, color: Colors.white70)),
          ],
        ),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Trier',
            icon: const Icon(Icons.sort_rounded),
            initialValue: _sort,
            onSelected: (v) => _reset(() => _sort = v),
            itemBuilder: (_) => [
              for (final e in stockJournalSorts.entries)
                CheckedPopupMenuItem(value: e.key, checked: e.key == _sort, child: Text(e.value)),
            ],
          ),
          IconButton(tooltip: 'Actualiser', icon: const Icon(Icons.refresh_rounded), onPressed: _load),
        ],
      ),
      body: Column(
        children: [
          _filters(),
          Expanded(child: _list()),
          _pager(),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------------- Filtres

  Widget _filters() {
    final f = DateFormat('dd/MM/yy');
    final rangeLabel = _range == null ? 'Toute la période' : '${f.format(_range!.start)} – ${f.format(_range!.end)}';
    InputDecoration deco(String label, IconData icon, TextEditingController c) => InputDecoration(
      labelText: label,
      isDense: true,
      filled: true,
      fillColor: Colors.white,
      prefixIcon: Icon(icon, size: 18),
      suffixIcon: c.text.isEmpty
          ? null
          : IconButton(
              icon: const Icon(Icons.close, size: 16),
              onPressed: () {
                c.clear();
                _reset(() {});
              },
            ),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: StockColors.border),
      ),
    );

    return Container(
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  textInputAction: TextInputAction.search,
                  decoration: deco('Rechercher (article, n°, lieu…)', Icons.search, _searchCtrl),
                  onChanged: _onTextChanged,
                  onSubmitted: (_) => _reset(() {}),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: TextField(
                  controller: _userCtrl,
                  textInputAction: TextInputAction.search,
                  decoration: deco('Utilisateur', Icons.person_outline, _userCtrl),
                  onChanged: _onTextChanged,
                  onSubmitted: (_) => _reset(() {}),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _pickRange,
                  icon: const Icon(Icons.date_range_outlined, size: 17),
                  label: Text(rangeLabel, style: const TextStyle(fontSize: 12.5), overflow: TextOverflow.ellipsis),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: StockColors.tealDark,
                    side: const BorderSide(color: StockColors.border),
                    alignment: Alignment.centerLeft,
                  ),
                ),
              ),
              if (_range != null)
                IconButton(
                  tooltip: 'Toute la période',
                  icon: const Icon(Icons.close, size: 18),
                  onPressed: () => _reset(() => _range = null),
                ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  stockJournalSorts[_sort]!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11.5, color: StockColors.muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          _chips([
            _chip('Toutes catégories', _type == null, () => _reset(() => _type = null)),
            for (final e in stockJournalTypes.entries)
              _chip(e.value, _type == e.key, () => _reset(() => _type = _type == e.key ? null : e.key)),
          ]),
          const SizedBox(height: 4),
          _chips([
            _chip('Toute action', _action == null, () => _reset(() => _action = null)),
            for (final e in _actions.entries)
              _chip(
                e.value.$1,
                _action == e.key,
                () => _reset(() => _action = _action == e.key ? null : e.key),
                icon: e.value.$3,
                color: e.value.$2,
              ),
          ]),
        ],
      ),
    );
  }

  Widget _chips(List<Widget> chips) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      children: [for (final c in chips) Padding(padding: const EdgeInsets.only(right: 6), child: c)],
    ),
  );

  Widget _chip(String label, bool selected, VoidCallback onTap, {IconData? icon, Color? color}) => ChoiceChip(
    label: Text(label, style: const TextStyle(fontSize: 12.5)),
    selected: selected,
    onSelected: (_) => onTap(),
    avatar: icon == null ? null : Icon(icon, size: 15, color: color),
    selectedColor: StockColors.tealTint,
    side: BorderSide(color: selected ? StockColors.teal : StockColors.border),
    visualDensity: VisualDensity.compact,
    showCheckmark: false,
  );

  // -------------------------------------------------------------------------- Liste

  Widget _list() {
    if (_error != null && _items == null) {
      return Center(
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
      );
    }
    if (_items == null) return const Center(child: CircularProgressIndicator(color: StockColors.teal));

    final from = _total == 0 ? 0 : _page * _pageSize + 1;
    final to = _page * _pageSize + _items!.length;
    return Stack(
      children: [
        RefreshIndicator(
          color: StockColors.teal,
          onRefresh: _load,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 16),
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      _total == 0 ? 'Aucune action' : '$from–$to sur $_total action${_total > 1 ? 's' : ''}',
                      style: const TextStyle(fontWeight: FontWeight.w700, color: StockColors.ink, fontSize: 13),
                    ),
                  ),
                  if (_filtered)
                    TextButton.icon(
                      onPressed: _clearAll,
                      icon: const Icon(Icons.filter_alt_off_outlined, size: 16),
                      label: const Text('Effacer les filtres'),
                      style: TextButton.styleFrom(foregroundColor: StockColors.tealDark),
                    ),
                ],
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(_error!, style: const TextStyle(color: Color(0xFF9B1C1C), fontSize: 12.5)),
                ),
              if (_items!.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(top: 60),
                  child: Text(
                    'Aucune action pour ces filtres.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: StockColors.muted),
                  ),
                ),
              for (final e in _items!) _row(e),
            ],
          ),
        ),
        if (_loading)
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(minHeight: 2, color: StockColors.teal),
          ),
      ],
    );
  }

  Widget _row(StockJournalEntry e) {
    final meta = _actions[e.action] ?? (e.action, StockColors.muted, Icons.circle_outlined);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _showDetail(e),
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: StockColors.border),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 16,
                  backgroundColor: meta.$2.withValues(alpha: 0.1),
                  child: Icon(meta.$3, size: 17, color: meta.$2),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        e.details,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13.5, color: StockColors.ink, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 4),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _tag(stockJournalTypes[e.type] ?? e.collection),
                          Text(
                            '${e.userName} · ${e.at == null ? '' : DateFormat('dd/MM/yyyy HH:mm').format(e.at!)}',
                            style: const TextStyle(fontSize: 11.5, color: StockColors.muted),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: StockColors.muted, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _tag(String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
    decoration: BoxDecoration(color: StockColors.tealTint, borderRadius: BorderRadius.circular(6)),
    child: Text(
      text,
      style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700, color: StockColors.tealDark),
    ),
  );

  void _showDetail(StockJournalEntry e) {
    final meta = _actions[e.action] ?? (e.action, StockColors.muted, Icons.circle_outlined);
    Widget line(String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(label, style: const TextStyle(color: StockColors.muted, fontSize: 12.5)),
          ),
          Expanded(
            child: Text(value, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
          ),
        ],
      ),
    );
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(meta.$3, color: meta.$2),
                  const SizedBox(width: 8),
                  Text(
                    meta.$1,
                    style: TextStyle(color: meta.$2, fontWeight: FontWeight.w800, fontSize: 16),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SelectableText(e.details, style: const TextStyle(fontSize: 14.5, color: StockColors.ink)),
              const Divider(height: 24),
              line('Utilisateur', e.userName),
              line('Catégorie', stockJournalTypes[e.type] ?? e.collection),
              line('Date', e.at == null ? '—' : DateFormat('dd/MM/yyyy à HH:mm:ss').format(e.at!)),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------- Pagination

  Widget _pager() {
    if (_items == null) return const SizedBox.shrink();
    final busy = _loading;
    return Material(
      color: Colors.white,
      elevation: 6,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Première page',
                icon: const Icon(Icons.first_page_rounded),
                onPressed: busy || _page == 0 ? null : () => _goTo(0),
              ),
              IconButton(
                tooltip: 'Page précédente',
                icon: const Icon(Icons.chevron_left_rounded),
                onPressed: busy || _page == 0 ? null : () => _goTo(_page - 1),
              ),
              Expanded(
                child: Text(
                  'Page ${_page + 1} / $_pages',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                ),
              ),
              IconButton(
                tooltip: 'Page suivante',
                icon: const Icon(Icons.chevron_right_rounded),
                onPressed: busy || _page >= _pages - 1 ? null : () => _goTo(_page + 1),
              ),
              IconButton(
                tooltip: 'Dernière page',
                icon: const Icon(Icons.last_page_rounded),
                onPressed: busy || _page >= _pages - 1 ? null : () => _goTo(_pages - 1),
              ),
              PopupMenuButton<int>(
                tooltip: 'Lignes par page',
                initialValue: _pageSize,
                onSelected: (v) => _reset(() => _pageSize = v),
                itemBuilder: (_) => [for (final n in _pageSizes) PopupMenuItem(value: n, child: Text('$n par page'))],
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                  child: Text(
                    '$_pageSize / page',
                    style: const TextStyle(fontSize: 12, color: StockColors.tealDark, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
