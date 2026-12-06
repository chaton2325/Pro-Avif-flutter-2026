import 'package:flutter/material.dart';
import '../models/farm.dart';
import '../models/usine.dart';
import '../models/usine_user.dart';
import '../models/user.dart';
import '../services/mongo_service.dart';
import '../services/permission_service.dart';
import '../utils/daily_report_colors.dart';
import '../widgets/access_widgets.dart' show popOnce;
import '../widgets/blocking_loader.dart';
import '../widgets/daily_report_widgets.dart';
import 'login_screen.dart';
import 'usine_home_screen.dart';
import 'daily_report_validator_home_screen.dart';
import 'user_dashboard.dart';
import 'stock/stock_home_screen.dart';

/// Écran de choix de module pour un utilisateur usine qui a plusieurs espaces :
/// - Usine Aliment (modules production, stock, livraisons...)
/// - Validations Expéditions (validation expéditions œufs vers couvoir)
/// - Pesées, si la console « Accès & permissions » lui en a donné sur au moins une ferme.
///   Le bouton apparaît / disparaît tout seul (écoute de [PermissionService]).
///
/// Les modules s'ouvrent PAR-DESSUS cet écran (push, pas pushReplacement) : la flèche
/// retour de leur barre ramène ici pour changer de module.
class UsineModuleChoiceScreen extends StatefulWidget {
  final UsineUser user;

  const UsineModuleChoiceScreen({super.key, required this.user});

  static const peseesKeys = ['pesees.saisir', 'pesees.historique', 'pesees.analyses'];

  /// Le compte usine a-t-il des pesées sur au moins une ferme ?
  static bool hasPesees() {
    final ps = PermissionService.instance;
    return peseesKeys.any((k) => ps.farmsFor(k) == null ? ps.can(k) : ps.farmsFor(k)!.isNotEmpty);
  }

  /// Nombre d'espaces proposés (l'écran de connexion n'affiche ce choix que s'il y en a 2+).
  static int spacesFor(UsineUser user) =>
      (user.modules.contains('usine') ? 1 : 0) +
      (user.modules.contains('validations_expeditions') ? 1 : 0) +
      (hasPesees() ? 1 : 0) +
      (PermissionService.instance.canAny(stockPermissionKeys) ? 1 : 0);

  @override
  State<UsineModuleChoiceScreen> createState() => _UsineModuleChoiceScreenState();
}

class _UsineModuleChoiceScreenState extends State<UsineModuleChoiceScreen> {
  final _perms = PermissionService.instance;
  UsineUser get user => widget.user;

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

  /// Pesées pour un compte usine : on choisit la ferme (parmi celles autorisées), puis on
  /// ouvre l'espace Pesées habituel au nom de ce compte, rattaché à cette ferme.
  Future<void> _openPesees(BuildContext context) async {
    Set<String>? allowed = {}; // null = toutes les fermes
    for (final k in UsineModuleChoiceScreen.peseesKeys) {
      final f = _perms.farmsFor(k);
      if (f == null) {
        if (_perms.can(k)) {
          allowed = null;
          break;
        }
      } else {
        allowed!.addAll(f);
      }
    }
    final farms = (await runBlocking(
      context,
      () => MongoService().getFarms(),
    )).where((f) => allowed == null || allowed.contains(f.id)).toList()..sort((a, b) => a.name.compareTo(b.name));
    if (!context.mounted) return;
    if (farms.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text("Aucune ferme ne vous est attribuée pour les pesées. Contactez l'administrateur."),
        ),
      );
      return;
    }
    final farm = farms.length == 1
        ? farms.first
        : await showModalBottomSheet<Farm>(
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
    if (farm == null || !context.mounted) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => UserDashboard(
          // Compte usine vu comme un peseur de cette ferme (mêmes écrans, son nom sur les pesées).
          user: User(id: user.id, name: user.name, password: '', role: 'user', farmId: farm.id),
        ),
      ),
    );
    _perms.refresh();
  }

  void _logout(BuildContext context) {
    _perms.stop();
    MongoService().logoutUsineUser();
    Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const LoginScreen()));
  }

  Future<void> _enterUsine(BuildContext context, Usine usine) async {
    final mongoService = MongoService();
    final permissions = await runBlocking(
      context,
      () => mongoService.getEffectivePermissions(user.id!, usineId: usine.id),
    );
    if (!context.mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => UsineHomeScreen(usine: usine, usineUser: user, permissions: permissions),
      ),
    );
  }

  Future<void> _enterValidator(BuildContext context, Usine usine) async {
    if (!context.mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DailyReportValidatorHomeScreen(usineUser: user, usine: usine),
      ),
    );
  }

  Future<void> _pickUsineAndEnter(BuildContext context, Future<void> Function(BuildContext, Usine) onEnter) async {
    final mongoService = MongoService();
    final (assignments, usines) = await runBlocking(
      context,
      () async => (await mongoService.getPosteAssignments(userId: user.id), await mongoService.getUsines()),
    );
    final usineIds = assignments.map((a) => a.usineId).toSet().toList();
    final assignedUsines = usines.where((u) => usineIds.contains(u.id)).toList();

    if (!context.mounted) return;
    if (assignedUsines.length == 1) {
      await onEnter(context, assignedUsines.first);
    } else {
      _showUsinePicker(context, assignedUsines, onEnter);
    }
  }

  void _showUsinePicker(BuildContext context, List<Usine> usines, Future<void> Function(BuildContext, Usine) onEnter) {
    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text(
          'Choisissez une usine',
          style: TextStyle(color: Colors.orange, fontWeight: FontWeight.bold),
        ),
        content: SizedBox(
          width: 320,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: usines
                .map(
                  (u) => ListTile(
                    leading: const Icon(Icons.factory_rounded, color: Colors.orange),
                    title: Text(u.name),
                    onTap: () {
                      // Ferme la fenêtre puis entre avec le contexte de l'ÉCRAN : celui de la
                      // fenêtre n'existe plus après pop (avant, rien ne se passait).
                      if (!(ModalRoute.of(dialogContext)?.isCurrent ?? false)) return; // double appui
                      popOnce(dialogContext);
                      onEnter(context, u);
                    },
                  ),
                )
                .toList(),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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
                        onPressed: () => _logout(context),
                        tooltip: 'Déconnexion',
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Bonjour, ${user.name}',
                    style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 24, color: Colors.white),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Choisissez un espace de travail',
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.82), fontSize: 13.5),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 440),
                    child: Column(
                      children: [
                        if (user.modules.contains('usine')) ...[
                          DailyReportMenuTile(
                            icon: Icons.factory_outlined,
                            color: Colors.orange.shade700,
                            title: 'Usine Aliment',
                            subtitle: 'Production, stock, livraisons, référentiel...',
                            tag: 'MODULE USINE',
                            onTap: () => _pickUsineAndEnter(context, _enterUsine),
                          ),
                          const SizedBox(height: 16),
                        ],
                        if (user.modules.contains('validations_expeditions')) ...[
                          DailyReportMenuTile(
                            icon: Icons.egg_rounded,
                            color: DailyReportColors.purple600,
                            title: 'Validations Expéditions',
                            subtitle: 'Valider les expéditions d\'œufs vers couvoir',
                            tag: 'VALIDATION ŒUFS',
                            onTap: () => _pickUsineAndEnter(context, _enterValidator),
                          ),
                          const SizedBox(height: 16),
                        ],
                        if (UsineModuleChoiceScreen.hasPesees())
                          DailyReportMenuTile(
                            icon: Icons.monitor_weight_outlined,
                            color: Colors.blue.shade700,
                            title: 'Pesées',
                            subtitle: 'Suivi hebdomadaire des poids',
                            tag: 'PESÉES',
                            onTap: () => _openPesees(context),
                          ),
                        if (_perms.canAny(stockPermissionKeys)) ...[
                          const SizedBox(height: 16),
                          DailyReportMenuTile(
                            icon: Icons.inventory_2_outlined,
                            color: const Color(0xFF0E7490),
                            title: 'Stock matériel',
                            subtitle: 'Vaccins, médicaments, matériel, frigos',
                            tag: 'STOCK',
                            onTap: () async {
                              await Navigator.push(context, MaterialPageRoute(builder: (_) => const StockHomeScreen()));
                              _perms.refresh();
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
