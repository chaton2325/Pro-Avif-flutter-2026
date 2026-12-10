import 'package:flutter/material.dart';
import '../../models/stock.dart';
import '../../services/permission_service.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/blocking_loader.dart';
import '../../widgets/stock_widgets.dart';
import 'stock_buildings_stock_screen.dart';
import 'stock_usage_history_screen.dart';
import 'stock_exits_history_screen.dart';
import 'stock_item_form_screen.dart';
import 'stock_location_form_screen.dart';
import 'stock_settings_screen.dart';
import 'stock_stores_screen.dart';
import 'stock_catalog_screen.dart';
import 'stock_deliveries_screen.dart';
import 'stock_material_screen.dart';
import 'stock_need_edit_screen.dart';
import 'stock_needs_screen.dart';
import 'stock_tracking_screen.dart';
import 'stock_journal_screen.dart';
import 'stock_inventories_screen.dart';
import 'stock_fridges_screen.dart';
import 'stock_receptions_screen.dart';

/// Un espace du module (une carte de l'accueil) : visible si le compte a au moins une des
/// permissions [keys] (ou s'il est administrateur).
class _StockSpace {
  final String title;
  final String subtitle;
  final IconData icon;
  final List<String> keys;
  final String module; // module de développement qui l'apporte (M1…M8)

  const _StockSpace(this.title, this.subtitle, this.icon, this.keys, this.module);
}

const _spaces = [
  // Ordre du travail : ce qu'on a en stock → ce qui entre → ce qui sort → suivi → réglages.
  _StockSpace('Catalogue', 'Articles, lots, contenu des lieux', Icons.inventory_2_outlined, [
    'stock.voir',
    'stock.deplacer',
  ], 'M3'),
  _StockSpace('Magasins', "Ce qu'il y a dans chaque magasin et ses frigos", Icons.warehouse_outlined, [
    'stock.voir',
    'stock.deplacer',
    'stock.receptionner',
    'stock.livrer',
  ], 'MAG'),
  _StockSpace('Stock des bâtiments', 'Combien de chaque matériel dans chaque bâtiment', Icons.home_work_outlined, [
    'stock.batiments',
    'stock.utiliser',
    'stock.sortir',
  ], 'BAT'),
  _StockSpace('Inventaires', 'Inventaire de départ, compter un bâtiment, valider', Icons.fact_check_outlined, [
    'stock.inventaire',
    'stock.inventaire.valider',
    'stock.livrer',
  ], 'INV'),
  _StockSpace('Frigos', 'Relevés de 22h, température, humidité', Icons.ac_unit_rounded, [
    'stock.temperatures',
    'stock.voir',
  ], 'M6'),
  _StockSpace(
    'Réceptions fournisseurs',
    'Matériel acheté qui arrive au magasin : saisir, valider',
    Icons.move_to_inbox_rounded,
    ['stock.receptionner', 'stock.valider_reception'],
    'M2',
  ),
  _StockSpace(
    'Envois du magasin',
    'Magasin → bâtiments : expédier, en route, réception au bâtiment',
    Icons.local_shipping_outlined,
    ['stock.besoins.valider', 'stock.envoi_direct', 'stock.livrer', 'stock.expedier', 'stock.recevoir'],
    'M4',
  ),
  _StockSpace(
    'Envois des bâtiments',
    'Bâtiment → bâtiment ou → magasin : expédier, en route, réception',
    Icons.swap_horiz_rounded,
    ['stock.livrer', 'stock.expedier', 'stock.recevoir', 'stock.recevoir_retour'],
    'M5',
  ),
  _StockSpace('Besoins', 'Liste des besoins, validation direction', Icons.checklist_rounded, [
    'stock.besoins',
    'stock.besoins.valider',
  ], 'M7'),
  _StockSpace('Suivi & alertes', 'Alertes, utilisation par lot, exports', Icons.query_stats_rounded, [
    'stock.suivi',
  ], 'M8'),
  _StockSpace('Déjà utilisé', 'Ce qui a été utilisé dans les bâtiments', Icons.history_toggle_off_rounded, [
    'stock.utilisations',
  ], 'USE'),
  _StockSpace('Sorties du stock', 'Ce qui est sorti des bâtiments : cassé, périmé, perdu…', Icons.logout_rounded, [
    'stock.sorties',
    'stock.sortir',
  ], 'SOR'),
  _StockSpace('Journal', 'Toutes les actions : qui, quoi, quand', Icons.history_rounded, ['stock.suivi'], 'JRN'),
  _StockSpace('Paramétrage', 'Catégories, magasins, frigos, articles', Icons.tune_rounded, ['stock.parametrer'], 'M1'),
];

/// Un onglet de la barre du bas : regroupe des espaces (modules). Un onglet sans aucun
/// espace visible pour le compte n'apparaît pas.
class _StockTab {
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final List<String> modules;

  const _StockTab(this.label, this.icon, this.selectedIcon, this.modules);
}

const _homeTab = _StockTab('Accueil', Icons.home_outlined, Icons.home_rounded, []);
const _setupTab = _StockTab('Réglages', Icons.tune_outlined, Icons.tune_rounded, ['M1']);
const _tabs = [
  _homeTab,
  _StockTab('Stock', Icons.inventory_2_outlined, Icons.inventory_2_rounded, ['M3', 'MAG', 'BAT', 'INV', 'M6', 'M2']),
  _StockTab('Mouvements', Icons.local_shipping_outlined, Icons.local_shipping_rounded, ['M4', 'M5', 'M7']),
  _StockTab('Suivi', Icons.query_stats_outlined, Icons.query_stats_rounded, ['M8', 'USE', 'SOR', 'JRN']),
  _setupTab,
];

/// Liste des permissions du module (pour savoir si un compte doit voir l'entrée « Stock »).
const stockPermissionKeys = [
  'stock.voir',
  'stock.batiments',
  'stock.parametrer',
  'stock.receptionner',
  'stock.valider_reception',
  'stock.deplacer',
  'stock.livrer',
  'stock.envoi_direct',
  'stock.expedier',
  'stock.recevoir',
  'stock.recevoir_retour',
  'stock.utiliser',
  'stock.sortir',
  'stock.sorties',
  'stock.utilisations',
  'stock.quantites',
  'stock.temperatures',
  'stock.besoins',
  'stock.besoins.valider',
  'stock.inventaire',
  'stock.inventaire.valider',
  'stock.suivi',
];

/// Accueil du module « Gestion du matériel en stock » : chiffres clés, catégories et un
/// espace par métier (magasinier, comptable, direction). Chaque compte ne voit que les
/// espaces de ses permissions ; l'administrateur voit tout. Les cartes apparaissent ou
/// disparaissent toutes seules quand l'admin change les permissions (PermissionService).
class StockHomeScreen extends StatefulWidget {
  final bool isAdmin;

  const StockHomeScreen({super.key, this.isAdmin = false});

  @override
  State<StockHomeScreen> createState() => _StockHomeScreenState();
}

class _StockHomeScreenState extends State<StockHomeScreen> {
  final _perms = PermissionService.instance;
  final _api = StockService.instance;
  StockMeta? _meta;
  Map<String, int> _todo = {}; // pastilles des cartes : ce qui attend quelqu'un
  String? _error;
  String _tab = _homeTab.label; // onglet affiché (par libellé : stable si des onglets disparaissent)

  @override
  void initState() {
    super.initState();
    _perms.addListener(_onPermissions);
    _load();
  }

  @override
  void dispose() {
    _perms.removeListener(_onPermissions);
    super.dispose();
  }

  void _onPermissions() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    _loadTodo();
    try {
      final meta = await StockService.instance.meta();
      if (mounted) setState(() => (_meta = meta, _error = null));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  /// Les chiffres des cartes ne bloquent jamais l'accueil : en cas d'erreur, pas de pastille.
  Future<void> _loadTodo() async {
    try {
      final t = await StockService.instance.todo();
      if (mounted) setState(() => _todo = t);
    } catch (_) {}
  }

  /// Pastille d'une carte : (nombre, détail) ou null s'il n'y a rien à faire.
  (int, String)? _badge(_StockSpace s) {
    int n(String k) => _todo[k] ?? 0;
    String parts(List<(int, String)> p) => p.where((e) => e.$1 > 0).map((e) => '${e.$1} ${e.$2}').join(' · ');
    final List<(int, String)> p = switch (s.module) {
      'M2' => [(n('receptions_to_validate'), 'à valider')],
      'M4' => [(n('deliveries_to_ship'), 'à expédier'), (n('deliveries_in_transit'), 'en route')],
      'M5' => [(n('transfers_to_ship'), 'à expédier'), (n('transfers_in_transit'), 'en route')],
      'M6' => [(n('lots_to_check'), 'lot(s) à vérifier')],
      'M7' => [(n('needs_to_validate'), 'à valider'), (n('needs_drafts'), 'brouillon(s)')],
      'M8' => [(n('alerts'), 'alerte(s)')],
      'INV' => [(n('inventories_to_validate'), 'à valider')],
      _ => const [],
    };
    final total = p.fold<int>(0, (a, e) => a + e.$1);
    return total == 0 ? null : (total, parts(p));
  }

  List<_StockSpace> get _visible => widget.isAdmin ? _spaces : _spaces.where((s) => _perms.canAny(s.keys)).toList();

  /// Espaces visibles d'un onglet.
  List<_StockSpace> _spacesOf(_StockTab t) => _visible.where((s) => t.modules.contains(s.module)).toList();

  /// Onglets à afficher : l'accueil, puis ceux qui ont au moins un espace pour ce compte
  /// (Réglages aussi pour les raccourcis de création).
  List<_StockTab> get _visibleTabs =>
      _tabs.where((t) => t == _homeTab || _spacesOf(t).isNotEmpty || (t == _setupTab && _canSetup)).toList();

  /// Total des pastilles d'un onglet (ce qui attend dans ses espaces).
  int _tabBadge(_StockTab t) => _spacesOf(t).fold(0, (a, s) => a + (_badge(s)?.$1 ?? 0));

  /// Espaces déjà construits : leur écran. Les autres affichent encore « BIENTÔT ».
  Widget? _screenFor(_StockSpace s) => switch (s.module) {
    'M1' => const StockSettingsScreen(),
    'M2' => StockReceptionsScreen(isAdmin: widget.isAdmin),
    'MAG' => StockStoresScreen(isAdmin: widget.isAdmin),
    'M3' => StockCatalogScreen(isAdmin: widget.isAdmin),
    'M4' => StockDeliveriesScreen(isAdmin: widget.isAdmin, farmId: _requestsOnlyFarmId),
    'M5' => StockMaterialScreen(isAdmin: widget.isAdmin),
    'BAT' => const StockBuildingsStockScreen(),
    'USE' => const StockUsageHistoryScreen(),
    'SOR' => const StockExitsHistoryScreen(),
    'M7' => StockNeedsScreen(isAdmin: widget.isAdmin),
    'M8' => StockTrackingScreen(isAdmin: widget.isAdmin),
    'M6' => StockFridgesScreen(isAdmin: widget.isAdmin),
    'JRN' => const StockJournalScreen(),
    'INV' => const StockInventoriesScreen(),
    _ => null,
  };

  Future<void> _open(_StockSpace s) async {
    final screen = _screenFor(s);
    if (screen != null) {
      await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
      _load(); // chiffres clés à jour au retour
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('« ${s.title} » arrive avec le module ${s.module}.')));
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _visibleTabs;
    // Onglet disparu (permission retirée) : retour à l'accueil.
    final tab = tabs.firstWhere((t) => t.label == _tab, orElse: () => _homeTab);
    return Scaffold(
      backgroundColor: StockColors.surface,
      body: RefreshIndicator(
        color: StockColors.teal,
        onRefresh: () async {
          await Future.wait([_load(), _perms.refresh()]);
        },
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverToBoxAdapter(child: _header()),
            if (_error != null)
              SliverFillRemaining(hasScrollBody: false, child: _errorView())
            else if (_meta == null)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator(color: StockColors.teal)),
              )
            else ...[
              ..._tabContent(tab),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
          ],
        ),
      ),
      bottomNavigationBar: tabs.length > 1 ? _navBar(tabs, tab) : null,
    );
  }

  /// Contenu de l'onglet : l'accueil garde la demande de matériel, ce qui attend et les
  /// catégories ; les autres onglets montrent leurs espaces.
  List<Widget> _tabContent(_StockTab tab) {
    if (tab == _homeTab) {
      final waiting = _visible.where((s) => _badge(s) != null).toList();
      final hasSpaces = _visible.isNotEmpty;
      return [
        if (_canRequest) SliverToBoxAdapter(child: _requestCard()),
        if (_visible.any((s) => s.module == 'BAT')) SliverToBoxAdapter(child: _buildingsStockButton()),
        if (waiting.isNotEmpty) ...[
          SliverToBoxAdapter(child: _sectionTitle('À faire')),
          _spacesGrid(waiting),
        ] else if (hasSpaces)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: StockColors.border),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.check_circle_outline_rounded, color: StockColors.teal),
                    SizedBox(width: 10),
                    Expanded(
                      child: Text('Rien en attente pour le moment.', style: TextStyle(fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        SliverToBoxAdapter(child: _categories(_meta!)),
        if (!hasSpaces) _spacesGrid(const []),
      ];
    }
    return [
      if (tab == _setupTab && _canSetup) SliverToBoxAdapter(child: _quickActions()),
      if (_spacesOf(tab).isNotEmpty) ...[
        SliverToBoxAdapter(child: _sectionTitle(tab == _setupTab ? 'Paramétrage' : tab.label)),
        _spacesGrid(_spacesOf(tab)),
      ],
    ];
  }

  /// Bouton bien visible : le stock de chaque matériel dans chaque bâtiment.
  Widget _buildingsStockButton() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
    child: FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: StockColors.teal,
        padding: const EdgeInsets.symmetric(vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
      onPressed: () => _open(_spaces.firstWhere((s) => s.module == 'BAT')),
      icon: const Icon(Icons.home_work_rounded),
      label: Text(
        _attached == null
            ? 'Stock des bâtiments'
            : (_attached!.length > 1 ? 'Stock de mes bâtiments' : 'Stock de mon bâtiment'),
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
      ),
    ),
  );

  Widget _navBar(List<_StockTab> tabs, _StockTab tab) {
    Widget icon(IconData i, int badge) => Badge(
      isLabelVisible: badge > 0,
      label: Text(badge > 99 ? '99+' : '$badge'),
      backgroundColor: const Color(0xFFD64545),
      child: Icon(i),
    );
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(color: StockColors.tealDark.withValues(alpha: .10), blurRadius: 14, offset: const Offset(0, -3)),
        ],
      ),
      child: NavigationBarTheme(
        data: NavigationBarThemeData(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          height: 68,
          indicatorColor: StockColors.tealTint,
          indicatorShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          iconTheme: WidgetStateProperty.resolveWith(
            (st) => IconThemeData(
              size: 24,
              color: st.contains(WidgetState.selected) ? StockColors.teal : StockColors.muted,
            ),
          ),
          labelTextStyle: WidgetStateProperty.resolveWith(
            (st) => TextStyle(
              fontSize: 11.5,
              fontWeight: st.contains(WidgetState.selected) ? FontWeight.w800 : FontWeight.w600,
              color: st.contains(WidgetState.selected) ? StockColors.tealDark : StockColors.muted,
            ),
          ),
        ),
        child: NavigationBar(
          selectedIndex: tabs.indexOf(tab),
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          onDestinationSelected: (i) {
            if (tabs[i] != tab) setState(() => _tab = tabs[i].label);
          },
          destinations: [
            for (final t in tabs)
              NavigationDestination(
                icon: icon(t.icon, _tabBadge(t)),
                selectedIcon: icon(t.selectedIcon, _tabBadge(t)),
                label: t.label,
              ),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    final m = _meta;
    return Container(
      decoration: const BoxDecoration(
        gradient: StockColors.headerGradient,
        borderRadius: BorderRadius.only(bottomLeft: Radius.circular(26), bottomRight: Radius.circular(26)),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 4, 16, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
                    tooltip: 'Retour',
                    onPressed: () => Navigator.maybePop(context),
                  ),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Stock matériel',
                          style: TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800),
                        ),
                        Text(
                          'Vaccins · médicaments · matériel',
                          style: TextStyle(color: Colors.white70, fontSize: 12.5),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.ac_unit_rounded, color: Colors.white38, size: 30),
                ],
              ),
              const SizedBox(height: 14),
              Padding(
                padding: const EdgeInsets.only(left: 12),
                child: Row(
                  children: [
                    _stat(m?.items, 'articles'),
                    const SizedBox(width: 8),
                    _stat(m?.magasins, 'magasins'),
                    const SizedBox(width: 8),
                    _stat(m?.frigos, 'frigos'),
                    const SizedBox(width: 8),
                    _stat(m?.lots, 'lots en stock'),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _stat(int? value, String label) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: .13), borderRadius: BorderRadius.circular(12)),
      child: Column(
        children: [
          Text(
            value?.toString() ?? '–',
            style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800),
          ),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white70, fontSize: 10.5),
          ),
        ],
      ),
    ),
  );

  Widget _sectionTitle(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
    child: Text(
      text.toUpperCase(),
      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: .6, color: StockColors.muted),
    ),
  );

  bool get _canSetup => widget.isAdmin || _perms.can('stock.parametrer');

  /// Faire la liste des besoins (ce qu'il faut aux bâtiments) : stock.besoins. Elle est ensuite
  /// validée (stock.besoins.valider), puis expédiée (stock.expedier).
  bool get _canRequest => widget.isAdmin || _perms.can('stock.besoins');

  /// Bâtiments auxquels le compte est rattaché (quel que soit son rôle) : il ne demande et ne
  /// voit que pour ceux-là. null = tous (super admin, ou compte rattaché à aucun bâtiment).
  List<String>? get _attached => widget.isAdmin ? null : _perms.attachedFarmIds;

  /// Rattaché à un seul bâtiment : il est choisi d'office.
  String? get _ownFarmId {
    final a = _attached;
    return a != null && a.length == 1 ? a.first : null;
  }

  /// Compte qui ne fait que DEMANDER (ni livrer, ni expédier, ni recevoir) : les Livraisons ne
  /// montrent que les demandes de son bâtiment.
  String? get _requestsOnlyFarmId {
    if (widget.isAdmin ||
        _perms.canAny([
          'stock.besoins.valider',
          'stock.envoi_direct',
          'stock.livrer',
          'stock.expedier',
          'stock.recevoir',
        ])) {
      return null;
    }
    return _ownFarmId;
  }

  /// Nouvelle liste des besoins.
  Future<void> _request() async {
    final changed = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => const StockNeedEditScreen()));
    if (changed == true && mounted) _load();
  }

  /// Les listes des besoins (brouillons, envoyées, validées).
  Future<void> _myRequests() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => StockNeedsScreen(isAdmin: widget.isAdmin)));
    _load();
  }

  /// Carte bien visible : demander à être ravitaillé en matériel, et suivre ses demandes.
  Widget _requestCard() {
    const orange = Color(0xFFE07B12);
    final mine = _attached != null;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: orange, width: 2),
        boxShadow: [BoxShadow(color: orange.withValues(alpha: .12), blurRadius: 10, offset: const Offset(0, 3))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Row(
            children: [
              Icon(Icons.outbox_rounded, color: orange, size: 20),
              SizedBox(width: 6),
              Text(
                'BESOIN DE MATÉRIEL ?',
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, letterSpacing: .5, color: orange),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            mine
                ? 'Faites la liste de ce qu\'il faut à votre bâtiment : elle est validée, puis expédiée.'
                : 'Faites la liste des besoins des bâtiments : elle est validée, puis expédiée.',
            style: const TextStyle(fontSize: 12.5, color: StockColors.muted),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: orange,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  onPressed: _request,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Liste des besoins', style: TextStyle(fontWeight: FontWeight.w800)),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: orange,
                  side: const BorderSide(color: orange),
                  padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                onPressed: _myRequests,
                child: Text(mine ? 'Mes besoins' : 'Suivi'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Crée un article directement depuis l'accueil (catégorie déjà choisie si [categoryId]).
  Future<void> _newItem([String? categoryId]) async {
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
            initialCategoryId: categoryId,
          ),
        ),
      );
      if (saved == true && mounted) {
        stockSnack(context, 'Article créé', ok: true);
        _load();
      }
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  /// Crée un magasin ou un frigo (un frigo est toujours rangé dans un magasin).
  Future<void> _newPlace(String type) async {
    try {
      final places = await runBlocking(context, () => _api.locations(type: 'magasin'));
      if (!mounted) return;
      final stores = places.where((l) => l.isActive).toList();
      if (type == 'frigo' && stores.isEmpty) {
        stockSnack(context, "Créez d'abord un magasin : un frigo se range toujours dans un magasin.");
        return;
      }
      final saved = await Navigator.push<String>(
        context,
        MaterialPageRoute(
          builder: (_) => StockLocationFormScreen(magasins: stores, initialType: type),
        ),
      );
      if (saved != null && mounted) {
        // le type a pu être changé dans le formulaire : on annonce celui qui a été enregistré
        stockSnack(context, saved == 'frigo' ? 'Frigo créé' : 'Magasin créé', ok: true);
        _load();
      }
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  /// Raccourcis de création (stock.parametrer) : deux cartes à bordure colorée pour bien les
  /// distinguer — articles (vert) et lieux de stockage (bleu).
  Widget _quickActions() {
    const green = Color(0xFF2E9D5B);
    const blue = Color(0xFF1E88C8);
    Widget action(Widget icon, String label, Color color, VoidCallback onTap) => Expanded(
      child: Material(
        color: color.withValues(alpha: .07),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: color.withValues(alpha: .35)),
            ),
            child: Column(
              children: [
                SizedBox(height: 26, child: Center(child: icon)),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, color: color),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    Widget card(IconData icon, String title, Color color, List<Widget> items) => Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: color, width: 2),
        boxShadow: [BoxShadow(color: color.withValues(alpha: .10), blurRadius: 10, offset: const Offset(0, 3))],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(width: 6),
              Text(
                title.toUpperCase(),
                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800, letterSpacing: .5, color: color),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (var i = 0; i < items.length; i++) ...[if (i > 0) const SizedBox(width: 8), items[i]],
            ],
          ),
        ],
      ),
    );
    Widget emoji(String e) => Text(e, style: const TextStyle(fontSize: 22));
    final cats = _meta?.categories.where((c) => c.isActive).toList() ?? [];
    return Column(
      children: [
        card(Icons.add_box_rounded, 'Créer un article', green, [
          for (final c in cats.take(3)) action(emoji(c.icon), '+ ${_singular(c.name)}', green, () => _newItem(c.id)),
          if (cats.length > 3) action(emoji('📦'), '+ Autre', green, () => _newItem()),
        ]),
        card(Icons.add_home_work_rounded, 'Créer un lieu de stockage', blue, [
          action(
            const Icon(Icons.warehouse_rounded, color: blue, size: 26),
            '+ Magasin',
            blue,
            () => _newPlace('magasin'),
          ),
          action(const Icon(Icons.kitchen_rounded, color: blue, size: 26), '+ Frigo', blue, () => _newPlace('frigo')),
        ]),
      ],
    );
  }

  /// « Vaccins » → « Vaccin », « Médicaments » → « Médicament » (libellé de bouton).
  static String _singular(String name) =>
      name.length > 3 && name.endsWith('s') ? name.substring(0, name.length - 1) : name;

  Widget _categories(StockMeta m) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _sectionTitle('Catégories'),
      SizedBox(
        height: 108,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: m.categories.length,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (_, i) {
            final c = m.categories[i];
            return Container(
              width: 150,
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: StockColors.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(c.icon, style: const TextStyle(fontSize: 22)),
                      const Spacer(),
                      if (c.requiresFridge)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: StockColors.tealTint,
                            borderRadius: BorderRadius.circular(99),
                          ),
                          child: const Text(
                            '❄ FRIGO',
                            style: TextStyle(fontSize: 9.5, fontWeight: FontWeight.w800, color: StockColors.tealDark),
                          ),
                        ),
                    ],
                  ),
                  const Spacer(),
                  Text(
                    c.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5),
                  ),
                  Text(
                    '${c.itemsCount} article${c.itemsCount > 1 ? 's' : ''}'
                    '${c.perishableDefault ? '' : ' · non périssable'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5, color: StockColors.muted),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    ],
  );

  Widget _spacesGrid(List<_StockSpace> spaces) {
    if (spaces.isEmpty) {
      return const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.fromLTRB(32, 24, 32, 0),
          child: Text(
            "Votre compte n'a encore aucun espace dans le stock. "
            "Dès que l'administrateur vous en donne un, il apparaîtra ici.",
            textAlign: TextAlign.center,
            style: TextStyle(color: StockColors.muted, height: 1.4),
          ),
        ),
      );
    }
    return SliverPadding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      sliver: SliverGrid.count(
        crossAxisCount: 2,
        mainAxisSpacing: 12,
        crossAxisSpacing: 12,
        childAspectRatio: 1.08,
        children: spaces.map(_spaceCard).toList(),
      ),
    );
  }

  Widget _spaceCard(_StockSpace s) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(18),
    child: InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: () => _open(s),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: StockColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: StockColors.tealTint, borderRadius: BorderRadius.circular(12)),
                  child: Icon(s.icon, color: StockColors.teal),
                ),
                const Spacer(),
                if (_badge(s) case final b?)
                  Container(
                    constraints: const BoxConstraints(minWidth: 26),
                    height: 26,
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(color: const Color(0xFFD64545), borderRadius: BorderRadius.circular(99)),
                    child: Text(
                      b.$1 > 99 ? '99+' : '${b.$1}',
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 13),
                    ),
                  ),
                if (_screenFor(s) == null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                    decoration: BoxDecoration(color: const Color(0xFFF0F2EF), borderRadius: BorderRadius.circular(99)),
                    child: const Text(
                      'BIENTÔT',
                      style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800, color: StockColors.muted),
                    ),
                  ),
              ],
            ),
            const Spacer(),
            Text(s.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
            const SizedBox(height: 2),
            if (_badge(s) case final b?)
              Text(
                b.$2,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: Color(0xFFB83232),
                  fontWeight: FontWeight.w700,
                  height: 1.25,
                ),
              )
            else
              Text(
                s.subtitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5, color: StockColors.muted, height: 1.25),
              ),
          ],
        ),
      ),
    ),
  );

  Widget _errorView() => Padding(
    padding: const EdgeInsets.all(24),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Text(
          _error!,
          textAlign: TextAlign.center,
          style: const TextStyle(color: Color(0xFF9B1C1C)),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: () {
            setState(() => _error = null);
            _load();
          },
          child: const Text('Réessayer'),
        ),
      ],
    ),
  );
}
