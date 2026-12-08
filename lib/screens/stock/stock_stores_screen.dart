import 'package:flutter/material.dart';
import '../../models/stock.dart';
import '../../services/permission_service.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/stock_location_contents.dart';
import '../../widgets/stock_widgets.dart';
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
    final stores = (_places ?? []).where((l) => !l.isFridge).toList();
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
                  if (stores.isEmpty)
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
                  for (final m in stores) _storeCard(m),
                ],
              ),
            ),
    );
  }

  Widget _storeCard(StockLocation m) {
    final fridges = _fridgesOf(m);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _open(m),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: StockColors.border),
            ),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: StockColors.tealTint, borderRadius: BorderRadius.circular(12)),
                  child: const Text('🏬', style: TextStyle(fontSize: 24)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(m.name, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15.5)),
                      const SizedBox(height: 2),
                      Text(
                        [
                          m.lotsCount == 0
                              ? 'vide'
                              : '${m.itemsCount} article${m.itemsCount > 1 ? 's' : ''} · '
                                    '${m.lotsCount} lot${m.lotsCount > 1 ? 's' : ''}',
                          if (fridges.isNotEmpty) '${fridges.length} frigo${fridges.length > 1 ? 's' : ''}',
                        ].join(' · '),
                        style: const TextStyle(fontSize: 12.5, color: StockColors.muted),
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.chevron_right_rounded, color: StockColors.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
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
                'appui long sur un lot pour le déplacer',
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
