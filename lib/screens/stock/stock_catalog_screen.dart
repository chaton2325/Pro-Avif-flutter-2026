import 'dart:async';

import 'package:flutter/material.dart';
import '../../models/stock.dart';
import '../../services/permission_service.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/blocking_loader.dart';
import '../../widgets/stock_location_contents.dart';
import '../../widgets/stock_widgets.dart';
import 'stock_item_form_screen.dart';
import 'stock_item_sheet_screen.dart';
import 'stock_location_form_screen.dart';

/// Catalogue (M3) : les ARTICLES avec leur stock total (alerte « BAS » sous le seuil) — un appui
/// ouvre la fiche de stock — et les LIEUX (magasins, frigos) — un appui montre leur contenu,
/// lot par lot, d'où l'on peut déplacer un lot (stock.deplacer).
class StockCatalogScreen extends StatefulWidget {
  final bool isAdmin;

  const StockCatalogScreen({super.key, this.isAdmin = false});

  @override
  State<StockCatalogScreen> createState() => _StockCatalogScreenState();
}

class _StockCatalogScreenState extends State<StockCatalogScreen> with SingleTickerProviderStateMixin {
  final _api = StockService.instance;
  late final TabController _tabs = TabController(length: 2, vsync: this);
  final _search = TextEditingController();
  Timer? _debounce;
  List<StockCategory> _cats = [];
  List<StockItem>? _items;
  List<StockLocation>? _places;
  String? _catId;
  bool _lowOnly = false;
  String? _error;

  bool get _canMove => widget.isAdmin || PermissionService.instance.can('stock.deplacer');
  bool get _canCreate => widget.isAdmin || PermissionService.instance.can('stock.parametrer');

  /// Crée un article sans quitter le catalogue (catégorie du filtre déjà choisie).
  Future<void> _newItem() async {
    try {
      final (cats, units) = await runBlocking(
        context,
        () async => (await _api.categories(), await _api.units(includeInactive: true)),
      );
      if (!mounted) return;
      final saved = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => StockItemFormScreen(
            categories: cats.where((c) => c.isActive).toList(),
            units: units,
            initialCategoryId: _catId,
          ),
        ),
      );
      if (saved == true && mounted) {
        stockSnack(context, 'Article créé', ok: true);
        _loadAll();
      }
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  /// Crée un magasin ou un frigo sans quitter le catalogue.
  Future<void> _newPlace() async {
    try {
      final places = await runBlocking(context, () => _api.locations(type: 'magasin'));
      if (!mounted) return;
      final saved = await Navigator.push<String>(
        context,
        MaterialPageRoute(builder: (_) => StockLocationFormScreen(magasins: places.where((l) => l.isActive).toList())),
      );
      if (saved != null && mounted) {
        stockSnack(context, saved == 'frigo' ? 'Frigo créé' : 'Magasin créé', ok: true);
        _loadAll();
      }
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  @override
  void initState() {
    super.initState();
    _tabs.addListener(() {
      if (!_tabs.indexIsChanging && mounted) setState(() {}); // le bouton + suit l'onglet
    });
    _loadAll();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _search.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  Future<void> _loadAll() async {
    try {
      final r = await Future.wait([_api.categories(), _api.locations()]);
      if (!mounted) return;
      setState(() {
        _cats = r[0] as List<StockCategory>;
        _places = r[1] as List<StockLocation>;
        _error = null;
      });
      await _loadItems();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _loadItems() async {
    try {
      final q = _search.text.trim();
      final items = await _api.items(categoryId: _catId, q: q.isEmpty ? null : q, low: _lowOnly);
      if (mounted) setState(() => _items = items);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  void _onSearch(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), _loadItems);
  }

  Future<void> _openItem(StockItem i) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => StockItemSheetScreen(
          itemId: i.id,
          canMove: _canMove,
          canExport: widget.isAdmin || PermissionService.instance.can('stock.suivi'),
          isAdmin: widget.isAdmin,
        ),
      ),
    );
    if (changed == true && mounted) _loadAll();
  }

  Future<void> _openPlace(StockLocation l) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          backgroundColor: StockColors.surface,
          appBar: AppBar(
            backgroundColor: Colors.white,
            surfaceTintColor: Colors.white,
            foregroundColor: StockColors.ink,
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Contenu ${l.isFridge ? 'du frigo' : 'du magasin'} ${l.name}',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
                ),
                Text(
                  [
                    if (l.parentName != null) l.parentName!,
                    if (_canMove) 'appui long sur un lot pour le déplacer',
                  ].join(' · '),
                  style: const TextStyle(fontSize: 12, color: StockColors.muted),
                ),
              ],
            ),
          ),
          body: StockLocationContents(
            locationId: l.id,
            locationName: l.name,
            canMove: _canMove,
            emptyText: l.isFridge ? 'Ce frigo est vide.' : 'Ce magasin est vide.',
          ),
        ),
      ),
    );
    if (mounted) _loadAll(); // un déplacement change les chiffres
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: StockColors.surface,
    floatingActionButton: !_canCreate || _error != null
        ? null
        : FloatingActionButton.extended(
            backgroundColor: StockColors.teal,
            foregroundColor: Colors.white,
            onPressed: _tabs.index == 0 ? _newItem : _newPlace,
            icon: const Icon(Icons.add_rounded),
            label: Text(_tabs.index == 0 ? 'Nouvel article' : 'Nouveau magasin / frigo'),
          ),
    appBar: AppBar(
      backgroundColor: StockColors.tealDark,
      foregroundColor: Colors.white,
      title: const Text('Catalogue', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
      bottom: TabBar(
        controller: _tabs,
        indicatorColor: Colors.white,
        labelColor: Colors.white,
        unselectedLabelColor: Colors.white60,
        labelStyle: const TextStyle(fontWeight: FontWeight.w700),
        tabs: const [
          Tab(text: 'Articles'),
          Tab(text: 'Lieux'),
        ],
      ),
    ),
    body: _error != null
        ? Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_error!, style: const TextStyle(color: Color(0xFF9B1C1C))),
                const SizedBox(height: 12),
                OutlinedButton(onPressed: _loadAll, child: const Text('Réessayer')),
              ],
            ),
          )
        : TabBarView(controller: _tabs, children: [_itemsTab(), _placesTab()]),
  );

  // --- Articles ----------------------------------------------------------------------------
  Widget _itemsTab() {
    final items = _items;
    return Column(
      children: [
        Container(
          color: Colors.white,
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: Column(
            children: [
              TextField(
                controller: _search,
                onChanged: _onSearch,
                decoration: stockInput(
                  'Rechercher un article',
                ).copyWith(prefixIcon: const Icon(Icons.search_rounded), isDense: true),
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 36,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  children: [
                    _chip('Tous', _catId == null && !_lowOnly, () {
                      _catId = null;
                      _lowOnly = false;
                    }),
                    _chip('⚠ Sous le seuil', _lowOnly, () => _lowOnly = !_lowOnly),
                    for (final c in _cats) _chip('${c.icon} ${c.name}', _catId == c.id, () => _catId = c.id),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: items == null
              ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
              : RefreshIndicator(
                  color: StockColors.teal,
                  onRefresh: _loadAll,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                    children: [
                      if (items.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 60),
                          child: Text(
                            _lowOnly ? 'Aucun article sous son seuil d\'alerte.' : 'Aucun article.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: StockColors.muted),
                          ),
                        ),
                      for (final i in items) _itemCard(i),
                    ],
                  ),
                ),
        ),
      ],
    );
  }

  Widget _chip(String label, bool on, VoidCallback change) => Padding(
    padding: const EdgeInsets.only(right: 6),
    child: ChoiceChip(
      label: Text(label, style: TextStyle(fontSize: 12.5, color: on ? Colors.white : StockColors.ink)),
      selected: on,
      showCheckmark: false,
      selectedColor: StockColors.teal,
      backgroundColor: Colors.white,
      onSelected: (_) {
        setState(change);
        _loadItems();
      },
    ),
  );

  Widget _itemCard(StockItem i) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openItem(i),
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: i.low ? const Color(0xFFF1D28F) : StockColors.border),
          ),
          child: Row(
            children: [
              StockPhoto(fileId: i.photoFileId, fallback: i.categoryIcon ?? '📦', size: 48),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      i.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                    ),
                    Text(
                      i.stock <= 0
                          ? 'Rupture'
                          : '${i.lotsCount} lot${i.lotsCount > 1 ? 's' : ''} · ${i.locations.join(', ')}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12, color: StockColors.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    stockQty(i.stock),
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: i.low ? StockColors.warn : StockColors.tealDark,
                    ),
                  ),
                  if (i.low)
                    const StockTag('BAS', background: StockColors.warnTint, foreground: StockColors.warn)
                  else
                    Text(i.unit, style: const TextStyle(fontSize: 11.5, color: StockColors.muted)),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );

  // --- Lieux -------------------------------------------------------------------------------
  Widget _placesTab() {
    final places = _places;
    if (places == null) return const Center(child: CircularProgressIndicator(color: StockColors.teal));
    final stores = places.where((l) => !l.isFridge).toList();
    return RefreshIndicator(
      color: StockColors.teal,
      onRefresh: _loadAll,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
        children: [
          if (places.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 60),
              child: Text(
                'Aucun lieu. Créez les magasins et frigos dans le Paramétrage.',
                textAlign: TextAlign.center,
                style: TextStyle(color: StockColors.muted),
              ),
            ),
          for (final m in stores) ...[
            _placeCard(m),
            for (final f in places.where((f) => f.isFridge && f.parentId == m.id))
              Padding(padding: const EdgeInsets.only(left: 22), child: _placeCard(f)),
          ],
          // Frigos dont le magasin n'est pas listé (cas limite).
          for (final f in places.where((f) => f.isFridge && !stores.any((m) => m.id == f.parentId))) _placeCard(f),
        ],
      ),
    );
  }

  Widget _placeCard(StockLocation l) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _openPlace(l),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: StockColors.border),
          ),
          child: Row(
            children: [
              Text(l.isFridge ? '❄' : '🏬', style: const TextStyle(fontSize: 20)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l.name,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              Text(
                l.lotsCount == 0
                    ? 'vide'
                    : '${l.itemsCount} article${l.itemsCount > 1 ? 's' : ''} · ${l.lotsCount} lot${l.lotsCount > 1 ? 's' : ''}',
                style: const TextStyle(fontSize: 12, color: StockColors.muted),
              ),
              const Icon(Icons.chevron_right_rounded, color: StockColors.muted),
            ],
          ),
        ),
      ),
    ),
  );
}
