import 'package:flutter/material.dart';
import '../../models/stock.dart';
import '../../services/permission_service.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/stock_location_contents.dart';
import '../../widgets/stock_widgets.dart';
import '../../widgets/store_drawing.dart';
import 'stock_location_form_screen.dart';

/// Magasins : chaque magasin avec ce qu'il contient (articles, lots) et ses frigos. Un appui
/// ouvre le contenu du magasin, lot par lot ; ses frigos s'ouvrent depuis la même page.
class StockStoresScreen extends StatefulWidget {
  final bool isAdmin;

  const StockStoresScreen({super.key, this.isAdmin = false});

  @override
  State<StockStoresScreen> createState() => _StockStoresScreenState();
}

class _StockStoresScreenState extends State<StockStoresScreen> {
  List<StockLocation>? _places;
  String? _error;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Un magasin correspond s'il porte le nom cherché, ou si un de ses frigos le porte.
  bool _matches(StockLocation m) {
    final q = stockFold(_search.text.trim());
    if (q.isEmpty) return true;
    return stockFold(m.name).contains(q) || _fridgesOf(m).any((f) => stockFold(f.name).contains(q));
  }

  bool get _canMove => widget.isAdmin || PermissionService.instance.can('stock.deplacer');

  /// Créer un magasin : réservé au paramétrage (stock.parametrer) ou à l'administrateur.
  bool get _canSetup => widget.isAdmin || PermissionService.instance.can('stock.parametrer');

  Future<void> _addStore() async {
    final saved = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => StockLocationFormScreen(
          magasins: (_places ?? []).where((l) => !l.isFridge).toList(),
          initialType: 'magasin',
        ),
      ),
    );
    if (saved == null || !mounted) return;
    stockSnack(context, saved == 'frigo' ? 'Frigo créé' : 'Magasin créé', ok: true);
    _load();
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final places = await StockService.instance.locations();
      if (mounted) {
        setState(() {
          _places = places.where((l) => l.isActive).toList();
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  List<StockLocation> _fridgesOf(StockLocation store) =>
      (_places ?? []).where((f) => f.isFridge && f.parentId == store.id).toList();

  Future<void> _open(StockLocation store) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => _StoreContentsScreen(store: store, fridges: _fridgesOf(store), canMove: _canMove),
      ),
    );
    if (mounted) _load(); // un déplacement change les chiffres
  }

  @override
  Widget build(BuildContext context) {
    final all = (_places ?? []).where((l) => !l.isFridge).toList();
    final stores = all.where(_matches).toList();
    return Scaffold(
      backgroundColor: StockColors.surface,
      appBar: AppBar(
        backgroundColor: StockColors.tealDark,
        foregroundColor: Colors.white,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Magasins', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            Text('Ce qu\'il y a dans chaque magasin', style: TextStyle(fontSize: 12, color: Colors.white70)),
          ],
        ),
      ),
      floatingActionButton: _canSetup && _places != null
          ? FloatingActionButton.extended(
              backgroundColor: StockColors.teal,
              foregroundColor: Colors.white,
              onPressed: _addStore,
              icon: const Icon(Icons.add_business_rounded),
              label: const Text('Ajouter un magasin', style: TextStyle(fontWeight: FontWeight.w800)),
            )
          : null,
      body: _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(_error!, style: const TextStyle(color: Color(0xFF9B1C1C))),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: _load, child: const Text('Réessayer')),
                ],
              ),
            )
          : _places == null
          ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
          : RefreshIndicator(
              color: StockColors.teal,
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 96),
                children: [
                  if (all.isNotEmpty) ...[
                    stockSearchField(_search, 'Rechercher un magasin (ou un de ses frigos)', () => setState(() {})),
                    const SizedBox(height: 6),
                    const Text(
                      'Touchez un magasin pour voir ce qu\'il contient.',
                      style: TextStyle(fontSize: 12.5, color: StockColors.muted),
                    ),
                    const SizedBox(height: 14),
                  ],
                  if (all.isNotEmpty && stores.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 40),
                      child: Text(
                        'Aucun magasin ne correspond à « ${_search.text.trim()} ».',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: StockColors.muted),
                      ),
                    ),
                  if (all.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 60),
                      child: Text(
                        _canSetup
                            ? 'Aucun magasin. Touchez « Ajouter un magasin » pour en créer un.'
                            : 'Aucun magasin pour le moment.',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: StockColors.muted),
                      ),
                    ),
                  if (stores.isNotEmpty) _grid(stores),
                ],
              ),
            ),
    );
  }

  Widget _grid(List<StockLocation> stores) => LayoutBuilder(
    builder: (context, c) {
      final cols = c.maxWidth > 560 ? 3 : 2;
      final w = (c.maxWidth - (cols - 1) * 14) / cols;
      return Wrap(
        spacing: 14,
        runSpacing: 20,
        children: [
          for (final m in stores)
            SizedBox(
              width: w,
              child: StoreDrawing(store: m, fridgesCount: _fridgesOf(m).length, onTap: () => _open(m)),
            ),
        ],
      );
    },
  );
}

/// Contenu d'un magasin, avec ses frigos en onglets : « Magasin » puis un onglet par frigo.
class _StoreContentsScreen extends StatelessWidget {
  final StockLocation store;
  final List<StockLocation> fridges;
  final bool canMove;

  const _StoreContentsScreen({required this.store, required this.fridges, required this.canMove});

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: 1 + fridges.length,
    child: Scaffold(
      backgroundColor: StockColors.surface,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        foregroundColor: StockColors.ink,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('🏬 ${store.name}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            if (canMove)
              const Text(
                'touchez « Déplacer » sur un lot pour le ranger ailleurs',
                style: TextStyle(fontSize: 12, color: StockColors.muted),
              ),
          ],
        ),
        bottom: fridges.isEmpty
            ? null
            : TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                labelColor: StockColors.tealDark,
                unselectedLabelColor: StockColors.muted,
                indicatorColor: StockColors.teal,
                labelStyle: const TextStyle(fontWeight: FontWeight.w700),
                tabs: [
                  const Tab(text: 'Magasin'),
                  for (final f in fridges) Tab(text: '❄ ${f.name}'),
                ],
              ),
      ),
      body: fridges.isEmpty
          ? StockLocationContents(
              locationId: store.id,
              locationName: store.name,
              canMove: canMove,
              emptyText: 'Ce magasin est vide.',
            )
          : TabBarView(
              children: [
                StockLocationContents(
                  locationId: store.id,
                  locationName: store.name,
                  canMove: canMove,
                  emptyText: 'Rien n\'est rangé directement dans ce magasin.',
                ),
                for (final f in fridges)
                  StockLocationContents(
                    locationId: f.id,
                    locationName: f.name,
                    canMove: canMove,
                    emptyText: 'Ce frigo est vide.',
                  ),
              ],
            ),
    ),
  );
}
