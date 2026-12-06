import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/farm.dart';
import '../models/farm_daily_report.dart';
import '../models/user.dart';
import '../services/mongo_service.dart';
import '../services/permission_service.dart';
import '../utils/daily_report_colors.dart';
import '../widgets/daily_report_widgets.dart';
import 'daily_report_form_screen.dart';
import 'daily_report_notifications_screen.dart';
import 'daily_report_summary_screen.dart';
import 'admin_room_transfers_screen.dart' show AdminRoomTransferEditScreen;
import 'current_headcount_screen.dart';
import 'current_egg_stock_screen.dart';
import 'farm_feed_stock_view_screen.dart';
import 'feed_reception_screen.dart';
import 'egg_shipment_screen.dart';
import 'egg_shipment_history_screen.dart';
import 'inventory_screen.dart';
import 'exit_history_screen.dart';

/// Accueil du rapport du jour (maquette écran 02) : statut, motif de renvoi éventuel, bouton
/// principal adaptatif — point d'entrée du parcours rédacteur.
class DailyReportHomeScreen extends StatefulWidget {
  final User user;

  const DailyReportHomeScreen({super.key, required this.user});

  @override
  State<DailyReportHomeScreen> createState() => _DailyReportHomeScreenState();
}

class _DailyReportHomeScreenState extends State<DailyReportHomeScreen> {
  final MongoService _mongoService = MongoService();
  Farm? _farm;
  FarmDailyReport? _report;
  bool _isLoading = true;
  String? _error;
  int _pendingReceptions = 0;

  String get _todayStr => DateFormat('yyyy-MM-dd').format(DateTime.now());

  @override
  void initState() {
    super.initState();
    PermissionService.instance.addListener(_onPermissionsChanged);
    _load();
  }

  @override
  void dispose() {
    PermissionService.instance.removeListener(_onPermissionsChanged);
    super.dispose();
  }

  // Une permission accordée ou retirée par l'admin fait apparaître / disparaître le bouton.
  void _onPermissionsChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    if (widget.user.farmId == null) {
      setState(() {
        _isLoading = false;
        _error = "Aucune ferme n'est assignée à ce compte.";
      });
      return;
    }
    final farm = await _mongoService.getFarmById(widget.user.farmId!);
    if (farm == null) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = 'Ferme introuvable.';
      });
      return;
    }
    final report = await _mongoService.getOrCreateTodayReport(
      farmId: farm.id!,
      date: _todayStr,
    );
    final pendingReceptions = await _mongoService.getPendingReceptionsCount(farmName: farm.name);
    if (!mounted) return;
    setState(() {
      _farm = farm;
      _report = report;
      _pendingReceptions = pendingReceptions;
      _isLoading = false;
      if (report == null) _error = 'Impossible de charger le rapport du jour.';
    });
  }

  void _openReport() {
    final report = _report;
    if (report == null) return;
    if (report.isEditable) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => DailyReportFormScreen(user: widget.user, report: report),
        ),
      ).then((_) => _load());
    } else {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => DailyReportSummaryScreen(
            user: widget.user,
            report: report,
            readOnly: true,
          ),
        ),
      );
    }
  }

  Color _statusColor(String status) => switch (status) {
    'valide' => DailyReportColors.green700,
    'a_corriger' => DailyReportColors.yellow600,
    'en_attente_validation' => DailyReportColors.yellow600,
    _ => Colors.grey.shade600,
  };

  IconData _statusIcon(String status) => switch (status) {
    'valide' => Icons.check_circle_rounded,
    'a_corriger' => Icons.error_outline_rounded,
    'en_attente_validation' => Icons.hourglass_top_rounded,
    _ => Icons.edit_note_rounded,
  };

  String _primaryLabel(String status) => switch (status) {
    'a_corriger' => 'Corriger le rapport',
    'en_attente_validation' => 'Voir le récapitulatif',
    'valide' => 'Voir le rapport',
    _ => 'Commencer / continuer',
  };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: DailyReportColors.surface,
      appBar: dailyReportAppBar(
        'Rapport Journalier',
        subtitle: _farm?.name,
        actions: [
          IconButton(
            icon: const Icon(Icons.notifications_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => DailyReportNotificationsScreen(user: widget.user)),
            ),
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator(color: DailyReportColors.green700))
          : _error != null
              ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView(
                    padding: const EdgeInsets.all(16),
                    children: [
                      _HeroStatusCard(
                        farm: _farm!,
                        report: _report!,
                        statusColor: _statusColor(_report!.status),
                        statusIcon: _statusIcon(_report!.status),
                      ),
                      if (_report!.status == 'a_corriger' && _report!.rejectionReason != null) ...[
                        const SizedBox(height: 14),
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: DailyReportColors.yellow100,
                            borderRadius: BorderRadius.circular(14),
                            border: Border(left: BorderSide(color: DailyReportColors.yellow500, width: 4)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Icon(Icons.priority_high_rounded, color: DailyReportColors.yellow600, size: 20),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: RichText(
                                      text: TextSpan(
                                        style: const TextStyle(color: Colors.black87, fontSize: 13),
                                        children: [
                                          const TextSpan(
                                            text: 'Motif du validateur : ',
                                            style: TextStyle(fontWeight: FontWeight.w800),
                                          ),
                                          TextSpan(text: '« ${_report!.rejectionReason} »'),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              if (_report!.rejectionFlags.isNotEmpty) ...[
                                const SizedBox(height: 10),
                                const Text(
                                  'À corriger précisément :',
                                  style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: Colors.black87),
                                ),
                                const SizedBox(height: 6),
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 6,
                                  children: [
                                    for (final f in _report!.rejectionFlags)
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                                        decoration: BoxDecoration(color: Colors.red.shade50, borderRadius: BorderRadius.circular(999)),
                                        child: Text(
                                          f.roomName != null ? '${f.roomName} · ${f.label}' : f.label,
                                          style: TextStyle(color: Colors.red.shade700, fontWeight: FontWeight.w700, fontSize: 11.5),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 22),
                      Container(
                        width: double.infinity,
                        height: 54,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(14),
                          gradient: const LinearGradient(colors: [DailyReportColors.green700, DailyReportColors.green600]),
                          boxShadow: [
                            BoxShadow(color: DailyReportColors.green700.withValues(alpha: 0.35), blurRadius: 14, offset: const Offset(0, 6)),
                          ],
                        ),
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: _openReport,
                            child: Center(
                              child: Text(
                                _primaryLabel(_report!.status),
                                style: const TextStyle(fontWeight: FontWeight.w800, color: Colors.white, fontSize: 15),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 26),
                      _actionsGrid(context),
                    ],
                  ),
                ),
    );
  }

  /// Actions du rédacteur en boutons carrés, deux par ligne (même esprit que "ACTIONS RAPIDES"
  /// du module Pesées, voir _buildQuickAction dans user_dashboard.dart) plutôt qu'empilées en
  /// pleine largeur — Wrap + largeur calculée (LayoutBuilder) pour qu'un nombre impair de
  /// tuiles (ex. "Expédier des œufs" masqué sans la permission) laisse simplement la dernière
  /// tuile seule sur sa ligne, jamais étirée.
  Widget _actionsGrid(BuildContext context) {
    final tiles = [
      (
        icon: Icons.local_shipping_outlined,
        color: DailyReportColors.yellow600,
        title: "Réception d'aliments",
        subtitle: "Livraisons de l'usine à confirmer",
        badgeCount: _pendingReceptions,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => FeedReceptionScreen(farmName: _farm!.name)),
        ),
      ),
      (
        icon: Icons.inventory_2_outlined,
        color: DailyReportColors.yellow500,
        title: 'Stock aliments',
        subtitle: 'Ce qui reste, par aliment',
        badgeCount: 0,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => FarmFeedStockViewScreen(farmName: _farm!.name)),
        ),
      ),
      (
        icon: Icons.groups_outlined,
        color: DailyReportColors.green600,
        title: 'Effectifs en cours',
        subtitle: 'Effectif actuel, par salle',
        badgeCount: 0,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => CurrentHeadcountScreen(farmName: _farm!.name)),
        ),
      ),
      // Le rédacteur déplace lui-même des sujets entre les salles de sa ferme (rapport du
      // jour) ; l'admin le consulte dans Suivi bâtiment > Transferts de sujets.
      (
        icon: Icons.swap_horiz_rounded,
        color: DailyReportColors.blue600,
        title: 'Déplacer des sujets',
        subtitle: 'Transfert entre salles, rapport du jour',
        badgeCount: 0,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => AdminRoomTransferEditScreen(farm: _farm!)),
        ).then((_) => _load()),
      ),
      // Consultation seule : les sorties se saisissent dans le rapport du jour.
      (
        icon: Icons.logout_rounded,
        color: DailyReportColors.blue600,
        title: 'Sorties de sujets',
        subtitle: 'Historique des ventes, réformes…',
        badgeCount: 0,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ExitHistoryScreen(farmId: _farm!.id!, farmName: _farm!.name),
          ),
        ),
      ),
      (
        icon: Icons.egg_outlined,
        color: DailyReportColors.purple600,
        title: 'Stock œufs',
        subtitle: 'Cumuls OAC/PO/DJ/CAS/SAL, par salle',
        badgeCount: 0,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => CurrentEggStockScreen(farmName: _farm!.name)),
        ),
      ),
      // Module Accès & permissions (rj.expeditions.creer) ; ancien interrupteur si non chargé.
      if (PermissionService.instance.can(
        'rj.expeditions.creer',
        farmId: widget.user.farmId,
        fallback: widget.user.canCreateEggShipments,
      ))
        (
          icon: Icons.local_shipping_rounded,
          color: DailyReportColors.purple600,
          title: 'Expédier des œufs',
          subtitle: 'Œufs à couver (OAC) vers un couvoir',
          badgeCount: 0,
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => EggShipmentScreen(farmName: _farm!.name)),
          ),
        ),
      // Toujours visible, contrairement à "Expédier des œufs" ci-dessus : voir l'historique
      // est une simple consultation (isAdmin: false → jamais de bouton Valider/Rejeter ici),
      // ça ne devrait pas dépendre de la permission de CRÉER une expédition — sinon un
      // rédacteur sans cette permission n'a plus aucun moyen de consulter ce qui a déjà été
      // expédié pour sa ferme.
      (
        icon: Icons.history_rounded,
        color: DailyReportColors.purple600,
        title: 'Historique expéditions',
        subtitle: "Expéditions déjà envoyées",
        badgeCount: 0,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => EggShipmentHistoryScreen(farmName: _farm!.name)),
        ),
      ),
      (
        icon: Icons.fact_check_outlined,
        color: DailyReportColors.green700,
        title: 'Inventaire',
        subtitle: 'Corriger le stock (aliment ou œufs)',
        badgeCount: 0,
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => InventoryScreen(farm: _farm!)),
        ),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 12.0;
        final tileWidth = (constraints.maxWidth - spacing) / 2;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final t in tiles)
              SizedBox(
                width: tileWidth,
                child: Badge(
                  isLabelVisible: t.badgeCount > 0,
                  label: Text('${t.badgeCount}'),
                  backgroundColor: Colors.red.shade600,
                  alignment: const Alignment(1.02, -1.05),
                  child: DailyReportSquareMenuTile(
                    icon: t.icon,
                    color: t.color,
                    title: t.title,
                    subtitle: t.subtitle,
                    onTap: t.onTap,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _HeroStatusCard extends StatelessWidget {
  final Farm farm;
  final FarmDailyReport report;
  final Color statusColor;
  final IconData statusIcon;

  const _HeroStatusCard({
    required this.farm,
    required this.report,
    required this.statusColor,
    required this.statusIcon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: dailyReportHeaderGradient,
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(color: DailyReportColors.green900.withValues(alpha: 0.25), blurRadius: 20, offset: const Offset(0, 10)),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.home_work_rounded, color: Colors.white, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  '${farm.name} · Lot ${report.lotNumber ?? "—"}',
                  style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: Colors.white),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            '${DateFormat('dd/MM/yyyy').format(DateTime.parse(report.date))}'
            '${report.ageDays != null ? " · ${report.ageDays} j / ${report.ageWeeks} sem" : ""}',
            style: TextStyle(color: Colors.white.withValues(alpha: 0.78), fontSize: 12.5),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(statusIcon, size: 14, color: statusColor),
                const SizedBox(width: 6),
                Text(
                  report.statusLabel.toUpperCase(),
                  style: TextStyle(color: statusColor, fontWeight: FontWeight.w800, fontSize: 11.5, letterSpacing: 0.3),
                ),
              ],
            ),
          ),
          if (report.submittedAt != null) ...[
            const SizedBox(height: 10),
            Text(
              'Soumis le ${DateFormat('dd/MM à HH:mm').format(report.submittedAt!)}',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontSize: 11.5),
            ),
          ],
        ],
      ),
    );
  }
}
