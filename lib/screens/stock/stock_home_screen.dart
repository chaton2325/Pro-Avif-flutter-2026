import 'package:flutter/material.dart';
import '../../models/stock.dart';
import '../../services/permission_service.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import 'stock_settings_screen.dart';
import 'stock_catalog_screen.dart';
import 'stock_deliveries_screen.dart';
import 'stock_material_screen.dart';
import 'stock_needs_screen.dart';
import 'stock_tracking_screen.dart';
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
  _StockSpace('Paramétrage', 'Catégories, magasins, frigos, articles', Icons.tune_rounded, ['stock.parametrer'], 'M1'),
  _StockSpace('Réceptions', 'Livraisons fournisseur à saisir et à valider', Icons.move_to_inbox_rounded, [
    'stock.receptionner',
    'stock.valider_reception',
  ], 'M2'),
  _StockSpace('Catalogue', 'Articles, lots, contenu des lieux', Icons.inventory_2_outlined, [
    'stock.voir',
    'stock.deplacer',
  ], 'M3'),
  _StockSpace('Livraisons', 'Sorties vers les bâtiments, réception au bâtiment', Icons.local_shipping_outlined, [
    'stock.livrer',
    'stock.recevoir',
  ], 'M4'),
  _StockSpace('Matériel', 'Dans les bâtiments, retours et transferts', Icons.swap_horiz_rounded, [
    'stock.livrer',
    'stock.recevoir',
  ], 'M5'),
  _StockSpace('Frigos', 'Relevés de 22h, température, humidité', Icons.ac_unit_rounded, [
    'stock.temperatures',
    'stock.voir',
  ], 'M6'),
  _StockSpace('Besoins', 'Liste des besoins, validation direction', Icons.checklist_rounded, [
    'stock.besoins',
    'stock.besoins.valider',
  ], 'M7'),
  _StockSpace('Suivi & alertes', 'Alertes, utilisation par lot, exports', Icons.query_stats_rounded, [
    'stock.suivi',
  ], 'M8'),
];

/// Liste des permissions du module (pour savoir si un compte doit voir l'entrée « Stock »).
const stockPermissionKeys = [
  'stock.voir',
  'stock.parametrer',
  'stock.receptionner',
  'stock.valider_reception',
  'stock.deplacer',
  'stock.livrer',
  'stock.temperatures',
  'stock.besoins',
  'stock.besoins.valider',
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
  StockMeta? _meta;
  String? _error;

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
    try {
      final meta = await StockService.instance.meta();
      if (mounted) setState(() => (_meta = meta, _error = null));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  List<_StockSpace> get _visible => widget.isAdmin ? _spaces : _spaces.where((s) => _perms.canAny(s.keys)).toList();

  /// Espaces déjà construits : leur écran. Les autres affichent encore « BIENTÔT ».
  Widget? _screenFor(_StockSpace s) => switch (s.module) {
    'M1' => const StockSettingsScreen(),
    'M2' => StockReceptionsScreen(isAdmin: widget.isAdmin),
    'M3' => StockCatalogScreen(isAdmin: widget.isAdmin),
    'M4' => StockDeliveriesScreen(isAdmin: widget.isAdmin),
    'M5' => StockMaterialScreen(isAdmin: widget.isAdmin),
    'M7' => StockNeedsScreen(isAdmin: widget.isAdmin),
    'M8' => StockTrackingScreen(isAdmin: widget.isAdmin),
    'M6' => StockFridgesScreen(isAdmin: widget.isAdmin),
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
              SliverToBoxAdapter(child: _categories(_meta!)),
              SliverToBoxAdapter(child: _sectionTitle('Espaces')),
              _spacesGrid(),
              const SliverToBoxAdapter(child: SizedBox(height: 24)),
            ],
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

  Widget _spacesGrid() {
    final spaces = _visible;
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
