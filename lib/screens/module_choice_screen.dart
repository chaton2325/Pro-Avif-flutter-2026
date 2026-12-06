import 'package:flutter/material.dart';
import '../models/farm.dart';
import '../models/user.dart';
import '../services/mongo_service.dart';
import '../services/permission_service.dart';
import '../utils/daily_report_colors.dart';
import '../widgets/access_widgets.dart' show popOnce;
import '../widgets/blocking_loader.dart';
import '../widgets/daily_report_widgets.dart';
import 'daily_report_home_screen.dart';
import 'egg_shipment_history_screen.dart';
import 'inventory_history_screen.dart';
import 'login_screen.dart';
import 'stock/stock_home_screen.dart';
import 'user_dashboard.dart';
import 'validator_overview_screen.dart';

/// Les espaces qu'un compte de ferme peut ouvrir depuis son accueil.
enum HomeDestination { pesees, rapport, suivi, expeditions, inventaires, stock }

/// Accueil d'un compte de ferme, construit à partir de ses permissions (module « Accès &
/// permissions ») : une carte par espace autorisé, rien d'autre. Il écoute
/// [PermissionService] : dès que l'admin accorde ou retire une permission, la carte
/// apparaît ou disparaît toute seule, sans se reconnecter.
///
/// Tant que les permissions n'ont pas pu être chargées (serveur ancien ou injoignable), on
/// retombe sur le comportement d'avant : Pesées + Rapport pour un rédacteur, Suivi pour un
/// validateur.
class ModuleChoiceScreen extends StatefulWidget {
  final User user;

  const ModuleChoiceScreen({super.key, required this.user});

  /// Espaces accessibles, dans l'ordre d'affichage. Utilisé aussi par l'écran de connexion
  /// pour choisir où envoyer le compte.
  static List<HomeDestination> destinationsFor(User user) {
    final ps = PermissionService.instance;
    final isValidateur = user.role == 'validateur';
    final farm = user.farmId;
    return [
      if (ps.canAny(['pesees.saisir', 'pesees.historique', 'pesees.analyses'], farmId: farm, fallback: !isValidateur))
        HomeDestination.pesees,
      if (farm != null &&
          ps.canAny(
            ['rj.rediger', 'rj.transferts', 'rj.receptions', 'rj.expeditions.creer', 'rj.inventaire.demander'],
            farmId: farm,
            fallback: !isValidateur,
          ))
        HomeDestination.rapport,
      if (ps.canAny(['rj.valider', 'rj.suivi'], fallback: isValidateur)) HomeDestination.suivi,
      if (ps.can('rj.expeditions.valider')) HomeDestination.expeditions,
      if (ps.can('rj.inventaire.valider')) HomeDestination.inventaires,
      if (ps.canAny(stockPermissionKeys)) HomeDestination.stock,
    ];
  }

  @override
  State<ModuleChoiceScreen> createState() => _ModuleChoiceScreenState();
}

class _ModuleChoiceScreenState extends State<ModuleChoiceScreen> {
  final _perms = PermissionService.instance;

  @override
  void initState() {
    super.initState();
    _perms.addListener(_onPermissionsChanged);
  }

  @override
  void dispose() {
    _perms.removeListener(_onPermissionsChanged);
    super.dispose();
  }

  void _onPermissionsChanged() {
    if (mounted) setState(() {});
  }

  void _logout() {
    _perms.stop();
    MongoService().logout();
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const LoginScreen()));
  }

  Future<void> _push(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    _perms.refresh(); // au retour, on revérifie tout de suite
  }

  /// Ouvre un écran de validation sur le périmètre de la permission : directement si une
  /// seule ferme (ou toutes), sinon on demande laquelle.
  Future<void> _openScoped(String key, Widget Function(String? farmName) build) async {
    final farmIds = _perms.farmsFor(key);
    if (farmIds == null) return _push(build(null));
    final farms = (await runBlocking(
      context,
      () => MongoService().getFarms(),
    )).where((f) => farmIds.contains(f.id)).toList()..sort((a, b) => a.name.compareTo(b.name));
    if (!mounted || farms.isEmpty) return;
    if (farms.length == 1) return _push(build(farms.first.name));
    final picked = await showModalBottomSheet<Farm>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('Quelle ferme ?', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            ),
            ...farms.map(
              (f) => ListTile(
                leading: const Icon(Icons.agriculture_rounded),
                title: Text(f.name),
                onTap: () => popOnce(ctx, f),
              ),
            ),
          ],
        ),
      ),
    );
    if (picked != null) await _push(build(picked.name));
  }

  Widget _tile(HomeDestination d) {
    final user = widget.user;
    switch (d) {
      case HomeDestination.pesees:
        return DailyReportMenuTile(
          icon: Icons.monitor_weight_outlined,
          color: Colors.orange.shade700,
          title: 'Pesées',
          subtitle: 'Suivi hebdomadaire des poids',
          onTap: () => _push(UserDashboard(user: user)),
        );
      case HomeDestination.rapport:
        return DailyReportMenuTile(
          icon: Icons.assignment_outlined,
          color: DailyReportColors.green700,
          title: 'Rapport Journalier',
          subtitle: 'Aliment, mortalité, production, personnel',
          onTap: () => _push(DailyReportHomeScreen(user: user)),
        );
      case HomeDestination.suivi:
        return DailyReportMenuTile(
          icon: Icons.fact_check_outlined,
          color: DailyReportColors.blue600,
          title: 'Suivi des rapports',
          subtitle: 'Valider ou renvoyer les rapports du jour',
          onTap: () => _push(ValidatorOverviewScreen(user: user)),
        );
      case HomeDestination.expeditions:
        return DailyReportMenuTile(
          icon: Icons.local_shipping_outlined,
          color: DailyReportColors.purple600,
          title: 'Valider les expéditions',
          subtitle: 'Œufs à couver en attente de validation',
          onTap: () => _openScoped(
            'rj.expeditions.valider',
            (farmName) =>
                EggShipmentHistoryScreen(farmName: farmName, isAdmin: true, initialFilter: 'en_attente_validation'),
          ),
        );
      case HomeDestination.inventaires:
        return DailyReportMenuTile(
          icon: Icons.inventory_2_outlined,
          color: DailyReportColors.yellow600,
          title: 'Valider les inventaires',
          subtitle: 'Corrections de stock demandées par les fermes',
          onTap: () => _openScoped(
            'rj.inventaire.valider',
            (farmName) =>
                InventoryHistoryScreen(farmName: farmName, isAdmin: true, initialFilter: 'en_attente_validation'),
          ),
        );
      case HomeDestination.stock:
        return DailyReportMenuTile(
          icon: Icons.inventory_2_outlined,
          color: const Color(0xFF0E7490),
          title: 'Stock matériel',
          subtitle: 'Vaccins, médicaments, matériel, frigos',
          onTap: () => _push(const StockHomeScreen()),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final destinations = ModuleChoiceScreen.destinationsFor(widget.user);
    return Scaffold(
      backgroundColor: DailyReportColors.surface,
      body: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(24, 8, 16, 28),
              decoration: const BoxDecoration(
                gradient: dailyReportHeaderGradient,
                borderRadius: BorderRadius.only(bottomLeft: Radius.circular(28), bottomRight: Radius.circular(28)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Pro Avif',
                          style: TextStyle(
                            color: Colors.white70,
                            fontWeight: FontWeight.w700,
                            fontSize: 12.5,
                            letterSpacing: 1.2,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.logout, color: Colors.white70, size: 20),
                        onPressed: _logout,
                        tooltip: 'Déconnexion',
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Bonjour, ${widget.user.name}',
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 24, color: Colors.white),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    destinations.isEmpty ? "Aucun espace pour l'instant" : 'Choisissez un espace de travail',
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.82), fontSize: 13.5),
                  ),
                ],
              ),
            ),
            Expanded(
              child: RefreshIndicator(
                onRefresh: _perms.refresh,
                child: ListView(
                  padding: const EdgeInsets.all(24),
                  children: [
                    Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 440),
                        child: destinations.isEmpty
                            ? const Padding(
                                padding: EdgeInsets.only(top: 40),
                                child: Text(
                                  "Votre compte n'a encore accès à aucun espace. "
                                  "Dès que l'administrateur vous en donne un, il apparaîtra ici.",
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: Colors.black54, height: 1.4),
                                ),
                              )
                            : Column(
                                children: [
                                  for (final d in destinations) ...[_tile(d), const SizedBox(height: 16)],
                                ],
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
