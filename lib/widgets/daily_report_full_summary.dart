import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/farm_daily_report.dart';
import '../models/lot_headcount.dart';
import '../utils/daily_report_colors.dart';
import 'daily_report_widgets.dart';

const Map<String, String> _kStaffStatusLabels = {
  'present': 'Présent',
  'repos': 'Repos',
  'absent': 'Absent',
  'malade': 'Malade',
  'permission': 'Permission',
  'affecte': 'Affecté',
  'sanctionne': 'Sanctionné',
};

/// Ordre d'affichage des groupes "Personnel" : positif d'abord (présent/affecté), puis
/// absences planifiées (repos/permission), puis ce qui mérite l'attention (absent/malade),
/// sanctionné en dernier — le plus sévère, jamais noyé dans le reste.
const List<String> _kStaffStatusOrder = ['present', 'affecte', 'repos', 'permission', 'absent', 'malade', 'sanctionne'];


/// Contenu complet d'un rapport journalier — effectifs par salle, aliment (reçu +
/// consommation par salle et par sexe), mortalité par salle, transferts, production
/// détaillée, traitements, personnel, observation. Un SEUL endroit pour cet affichage,
/// utilisé à la fois par le rédacteur (DailyReportSummaryScreen, avant envoi) et le
/// validateur (ValidatorReportDetailScreen, avant validation/renvoi) : sans ça, les deux
/// écrans dérivent l'un de l'autre et le validateur finit par voir moins d'informations que
/// le rédacteur qui a rempli le rapport.
class DailyReportFullSummary extends StatelessWidget {
  final FarmDailyReport report;

  /// Le bâtiment est-il en production ? Sinon la production (œufs) n'est pas affichée, sauf si
  /// le rapport en contient déjà (bâtiment repassé hors production après coup : jamais cacher
  /// une donnée saisie).
  final bool isProduction;

  const DailyReportFullSummary({super.key, required this.report, this.isProduction = true});

  bool get _showProduction =>
      isProduction ||
      report.production.any((p) => p.oac + p.po + p.dj + p.cas + p.sal > 0);

  List<RoomConsumptionEntry> _consumptionFor(String roomName) =>
      report.aliment.consumptionByRoom.where((c) => c.roomName == roomName).toList();

  /// Une couleur par aliment, stable pour tout le récapitulatif — assignée dans l'ordre de
  /// première apparition, jamais réutilisée tant qu'il reste une couleur libre dans la palette.
  Map<String, Color> get _alimentColors {
    final map = <String, Color>{};
    for (final c in report.aliment.consumptionByRoom) {
      final key = c.formulaId ?? c.formulaName ?? '?';
      map.putIfAbsent(key, () => DailyReportColors.alimentPalette[map.length % DailyReportColors.alimentPalette.length]);
    }
    // Le cumul peut porter un aliment qui n'a pas été consommé aujourd'hui (rien de nouveau
    // ce jour-là) — même palette pour qu'un aliment garde toujours la même couleur.
    for (final c in report.aliment.cumulativeConsumptionByRoom) {
      final key = c.formulaId ?? c.formulaName ?? '?';
      map.putIfAbsent(key, () => DailyReportColors.alimentPalette[map.length % DailyReportColors.alimentPalette.length]);
    }
    return map;
  }

  RoomHeadcount? _endCountFor(String roomName) {
    for (final e in report.endCounts) {
      if (e.roomName == roomName) return e;
    }
    return null;
  }

  RoomProduction? _productionFor(String roomName) {
    for (final p in report.production) {
      if (p.roomName == roomName) return p;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final totalFemaleProd = report.production.fold<int>(0, (a, p) => a + p.oac + p.po + p.dj + p.cas + p.sal);
    final totalFemaleEnd = report.endCounts.fold<int>(0, (a, r) => a + r.femaleCount) + report.clinicEnd.femaleCount;
    final totalMaleEnd = report.endCounts.fold<int>(0, (a, r) => a + r.maleCount) + report.clinicEnd.maleCount;

    final layingRate = report.layingRatePercent;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_showProduction) ...[
          Row(
            children: [
              Expanded(
                child: DailyReportStatTile(
                  value: '$totalFemaleProd',
                  label: 'Œufs produits (total)',
                  color: DailyReportColors.green700,
                  icon: Icons.egg_outlined,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DailyReportStatTile(
                  value: layingRate != null ? '${layingRate.toStringAsFixed(1)}%' : '—',
                  label: 'Taux de ponte',
                  color: DailyReportColors.purple600,
                  icon: Icons.percent_rounded,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          DailyReportStatTile(
            value: report.declassedPercent != null ? '${report.declassedPercent!.toStringAsFixed(1)}%' : '—',
            label: '% DE (PO + DJ + CAS + SAL)',
            color: DailyReportColors.purple600,
            icon: Icons.percent_rounded,
          ),
          const SizedBox(height: 10),
        ],
        Row(
          children: [
            Expanded(
              child: DailyReportStatTile(
                value: '$totalFemaleEnd F · $totalMaleEnd M',
                label: 'Effectif restant',
                color: DailyReportColors.green600,
                icon: Icons.groups_outlined,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: DailyReportStatTile(
                value: report.aliment.securityStockDays != null ? '${report.aliment.securityStockDays!.round()} j' : '—',
                label: 'Sécurité aliment',
                color: DailyReportColors.yellow600,
                icon: Icons.inventory_2_outlined,
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),

        DailyReportSectionLabel('Effectifs par salle', icon: Icons.groups_rounded),
        DailyReportCard(children: [_headcountTable()]),

        const SizedBox(height: 16),
        DailyReportSectionLabel('Mortalité', icon: Icons.trending_down_rounded),
        DailyReportCard(
          accentColor: Colors.red.shade600,
          children: [
            _rowHighlight(
              'Aujourd\'hui (F/M)',
              '${report.mortality.totalFemale} F · ${report.mortality.totalMale} M',
            ),
            _row('Cumul (F/M)', '${report.mortality.cumulativeFemale} F · ${report.mortality.cumulativeMale} M'),
            if (report.mortality.cumulativeByRoom.any((r) => r.femaleCount > 0 || r.maleCount > 0)) ...[
              const SizedBox(height: 4),
              Text('Cumul par salle', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 11.5, color: Colors.grey.shade600)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final r in report.mortality.cumulativeByRoom)
                    if (r.femaleCount > 0 || r.maleCount > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(color: Colors.red.withValues(alpha: 0.08), borderRadius: BorderRadius.circular(8)),
                        child: Text(
                          '${r.roomName} · ${r.femaleCount} F · ${r.maleCount} M',
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.red.shade700),
                        ),
                      ),
                ],
              ),
              const SizedBox(height: 6),
            ],
            if (report.mortality.rateFemalePercent != null || report.mortality.rateMalePercent != null)
              _row(
                'Taux cumulé (F/M)',
                '${report.mortality.rateFemalePercent?.toStringAsFixed(1) ?? "—"}% · '
                    '${report.mortality.rateMalePercent?.toStringAsFixed(1) ?? "—"}%',
              ),
            const Divider(),
            for (final m in report.mortality.byRoom)
              if (m.femaleCount > 0 || m.maleCount > 0) _row(m.roomName, '${m.femaleCount} F · ${m.maleCount} M'),
            if (report.mortality.clinic.femaleCount > 0 || report.mortality.clinic.maleCount > 0)
              _row('Clinique', '${report.mortality.clinic.femaleCount} F · ${report.mortality.clinic.maleCount} M'),
            if (report.mortality.totalFemale == 0 && report.mortality.totalMale == 0)
              Text('Aucune mortalité aujourd\'hui.', style: TextStyle(color: Colors.grey.shade500, fontSize: 12.5)),
          ],
        ),

        // Sorties (ventes, réformes…) : juste après la mortalité, même ordre que la saisie —
        // les deux font baisser les effectifs. Affiché même sans sortie ce jour dès qu'un cumul
        // existe, pour que le validateur voie toujours où en est le lot.
        if (report.exits.isNotEmpty || report.exitsCumulative.isNotEmpty) ...[
          const SizedBox(height: 16),
          DailyReportSectionLabel('Sorties de sujets (ventes, réformes…)', icon: Icons.logout_rounded),
          DailyReportCard(
            accentColor: DailyReportColors.blue600,
            children: [
              _rowHighlight(
                'Aujourd\'hui (F/M)',
                '${report.exits.fold<int>(0, (a, e) => a + e.femaleCount)} F · '
                    '${report.exits.fold<int>(0, (a, e) => a + e.maleCount)} M',
              ),
              for (final e in report.exits)
                _row('${e.reasonName} · ${e.roomName}', '${e.femaleCount} F · ${e.maleCount} M'),
              if (report.exits.isEmpty)
                Text('Aucune sortie aujourd\'hui.', style: TextStyle(color: Colors.grey.shade500, fontSize: 12.5)),
              if (report.exitsCumulative.isNotEmpty) ...[
                const Divider(),
                for (final c in report.exitsCumulative)
                  _row('Cumul ${c.reasonName}', '${c.femaleCount} F · ${c.maleCount} M'),
              ],
            ],
          ),
        ],

        const SizedBox(height: 16),
        DailyReportSectionLabel('Aliment', icon: Icons.grain_rounded),
        DailyReportCard(children: [
          _row('Reçu aujourd\'hui', '${report.aliment.receivedTotalKg} kg'),
          if (report.aliment.receivedDetail.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 6),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: report.aliment.receivedTotalsByFormula.entries
                    .map((e) => Chip(label: Text('${e.key} · ${e.value} kg')))
                    .toList(),
              ),
            ),
          const Divider(),
          Text('Consommation par salle', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: Colors.grey.shade700)),
          const SizedBox(height: 6),
          for (final start in report.startCounts) _consumptionBlock(start.roomName),
          if (report.aliment.cumulativeConsumptionByRoom.isNotEmpty) ...[
            const Divider(),
            Text('Cumul de consommation par salle', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: Colors.grey.shade700)),
            const SizedBox(height: 6),
            for (final start in report.startCounts) _consumptionCumulBlock(start.roomName),
          ],
          const Divider(),
          _row('Stock avant', '${report.aliment.stockBeforeKg} kg'),
          _row('Consommé (total)', '${report.aliment.totalConsumedKg} kg'),
          _row('Stock après', '${report.aliment.stockAfterKg} kg'),
        ]),

        if (report.eggShipments.isNotEmpty) ...[
          const SizedBox(height: 16),
          DailyReportSectionLabel('Expédition d\'œufs du jour', icon: Icons.local_shipping_outlined),
          DailyReportCard(children: [
            for (final e in report.eggShipments) ...[
              _row(
                '→ ${e.hatcheryName}${e.isPending ? " (en attente)" : ""}',
                'OAC ${e.oac} · PO ${e.po} · DJ ${e.dj} · CAS ${e.cas} · SAL ${e.sal}',
              ),
            ],
          ]),
        ],

        if (report.transfers.isNotEmpty) ...[
          const SizedBox(height: 16),
          DailyReportSectionLabel('Transferts entre salles', icon: Icons.swap_horiz_rounded),
          DailyReportCard(children: [
            for (final t in report.transfers) ...[
              _row('${t.fromRoom} → ${t.toRoom}', '${t.femaleCount} F · ${t.maleCount} M'),
            ],
          ]),
        ],

        const SizedBox(height: 16),
        DailyReportSectionLabel(_showProduction ? 'Production' : 'Eau', icon: Icons.egg_outlined),
        DailyReportCard(children: [
          if (_showProduction)
            for (final start in report.startCounts) ...[
              _productionBlock(start.roomName),
              const Divider(),
            ],
          _row('Eau consommée', '${report.waterLiters ?? 0} L'),
        ]),

        if (report.treatments.isNotEmpty) ...[
          const SizedBox(height: 16),
          DailyReportSectionLabel('Traitements', icon: Icons.medical_services_outlined),
          DailyReportCard(children: [
            for (final t in report.treatments) ...[
              _row(
                '${t.type} · ${t.name}',
                '${t.dose ?? "—"}${t.date != null ? " · ${DateFormat('dd/MM/yyyy').format(t.date!)}" : ""}',
              ),
            ],
          ]),
        ],

        if (report.staffStatuses.isNotEmpty) ...[
          const SizedBox(height: 16),
          DailyReportSectionLabel('Personnel', icon: Icons.badge_outlined),
          DailyReportCard(children: [
            for (final status in _kStaffStatusOrder) _staffStatusGroup(status),
            // Statuts inconnus (donnée ancienne ou externe) : ne jamais les faire disparaître
            // silencieusement, un dernier groupe générique les rassemble.
            _staffStatusGroup(null),
          ]),
        ],

        const SizedBox(height: 16),
        DailyReportSectionLabel('Visites', icon: Icons.person_pin_circle_outlined),
        DailyReportCard(children: [
          if (report.visits.isEmpty)
            Text('Aucune visite aujourd\'hui.', style: TextStyle(color: Colors.grey.shade500, fontSize: 12.5)),
          for (final v in report.visits) _row(v.name, v.details.isEmpty ? '—' : v.details),
        ]),

        if (report.observation != null && report.observation!.trim().isNotEmpty) ...[
          const SizedBox(height: 16),
          DailyReportSectionLabel('Observation', icon: Icons.notes_rounded),
          DailyReportCard(children: [
            Text(report.observation!, style: const TextStyle(fontSize: 13)),
          ]),
        ],
      ],
    );
  }

  /// Un groupe par statut ("Présent" → tout le monde présent listé dessous, etc.), chacun
  /// dans sa propre couleur — plutôt qu'une liste de puces "Nom · Statut" à relire une par
  /// une pour savoir qui est où. `status: null` = statuts inconnus (donnée ancienne),
  /// regroupés génériquement plutôt que de disparaître silencieusement.
  Widget _staffStatusGroup(String? status) {
    final members = status != null
        ? report.staffStatuses.where((s) => s.status == status).toList()
        : report.staffStatuses.where((s) => !_kStaffStatusOrder.contains(s.status)).toList();
    if (members.isEmpty) return const SizedBox.shrink();
    final color = status != null ? (kStaffStatusColors[status] ?? Colors.grey) : Colors.grey;
    final label = status != null ? (_kStaffStatusLabels[status] ?? status) : 'Autre';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Text(
                '${label.toUpperCase()} (${members.length})',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 11.5, color: color, letterSpacing: 0.3),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final m in members)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(999)),
                  child: Text(m.name, style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 12)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// Tableau « Début de journée / Restant » par salle (+ clinique et total), femelles et mâles
  /// côte à côte : plus lisible qu'une flèche « A → B » sur une seule ligne. La mortalité du
  /// jour n'est pas répétée ici, elle a sa propre carte (Mortalité).
  Widget _headcountTable() {
    final rows = <({String name, int sF, int sM, int eF, int eM})>[
      for (final start in report.startCounts)
        (
          name: start.roomName,
          sF: start.femaleCount,
          sM: start.maleCount,
          eF: _endCountFor(start.roomName)?.femaleCount ?? start.femaleCount,
          eM: _endCountFor(start.roomName)?.maleCount ?? start.maleCount,
        ),
      (
        name: 'Clinique',
        sF: report.clinicStart.femaleCount,
        sM: report.clinicStart.maleCount,
        eF: report.clinicEnd.femaleCount,
        eM: report.clinicEnd.maleCount,
      ),
    ];
    final totalSF = rows.fold<int>(0, (a, r) => a + r.sF);
    final totalSM = rows.fold<int>(0, (a, r) => a + r.sM);
    final totalEF = rows.fold<int>(0, (a, r) => a + r.eF);
    final totalEM = rows.fold<int>(0, (a, r) => a + r.eM);

    // Femelles en rose, mâles (coqs) en bleu — teinte claire en fond de colonne, foncée pour le texte.
    const femaleColor = Color(0xFFC2185B);
    const femaleBg = Color(0xFFFCE4EC);
    const maleColor = Color(0xFF1565C0);
    const maleBg = Color(0xFFE3F2FD);

    Widget cell(
      String text, {
      bool bold = false,
      bool header = false,
      TextAlign align = TextAlign.center,
      Color? color,
      Color? background,
    }) {
      return Container(
        color: background,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
        child: Text(
          text,
          textAlign: align,
          style: TextStyle(
            fontSize: header ? 11.5 : 12.5,
            fontWeight: bold || header ? FontWeight.w800 : FontWeight.w600,
            color: color ?? (header ? DailyReportColors.green900 : Colors.black87),
          ),
        ),
      );
    }

    TableRow dataRow(String name, int sF, int sM, int eF, int eM, {bool total = false}) {
      return TableRow(
        decoration: BoxDecoration(
          color: total ? DailyReportColors.green100 : null,
          border: Border(bottom: BorderSide(color: Colors.grey.shade200)),
        ),
        children: [
          cell(name, bold: true, align: TextAlign.left),
          cell('$sF', bold: total, color: femaleColor, background: femaleBg),
          cell('$eF', bold: true, color: femaleColor, background: femaleBg),
          cell('$sM', bold: total, color: maleColor, background: maleBg),
          cell('$eM', bold: true, color: maleColor, background: maleBg),
        ],
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: Table(
        columnWidths: const {
          0: FlexColumnWidth(2.2),
          1: FlexColumnWidth(1),
          2: FlexColumnWidth(1),
          3: FlexColumnWidth(1),
          4: FlexColumnWidth(1),
        },
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          // Une seule ligne d'en-tête ; les colonnes d'un même sexe se suivent (début puis
          // restant) pour comparer d'un coup d'œil.
          TableRow(
            decoration: BoxDecoration(
              color: DailyReportColors.green100,
              border: Border(bottom: BorderSide(color: Colors.grey.shade300)),
            ),
            children: [
              cell('Salle', header: true, align: TextAlign.left),
              cell('Début F', header: true, color: femaleColor, background: femaleBg),
              cell('Restant F', header: true, color: femaleColor, background: femaleBg),
              cell('Début M', header: true, color: maleColor, background: maleBg),
              cell('Restant M', header: true, color: maleColor, background: maleBg),
            ],
          ),
          for (final r in rows) dataRow(r.name, r.sF, r.sM, r.eF, r.eM),
          dataRow('Total', totalSF, totalSM, totalEF, totalEM, total: true),
        ],
      ),
    );
  }

  Widget _consumptionBlock(String roomName) {
    final entries = _consumptionFor(roomName).where((c) => c.quantityKg > 0).toList();
    final colors = _alimentColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(roomName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
          const SizedBox(height: 6),
          if (entries.isEmpty)
            Text('—', style: TextStyle(color: Colors.grey.shade400, fontSize: 12.5))
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final e in entries) _alimentCard(e, colors[e.formulaId ?? e.formulaName ?? '?']!),
              ],
            ),
        ],
      ),
    );
  }

  /// Une carte par aliment : nom, femelles et mâles collés ensemble (pas trois infos
  /// dispersées) — la pastille + couleur de bordure identifient l'aliment sans avoir à relire
  /// le nom quand une salle en consomme plusieurs.
  Widget _alimentCard(RoomConsumptionEntry e, Color color) {
    final hasSplit = e.femaleQuantityKg != null || e.maleQuantityKg != null;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Text(e.formulaName ?? '?', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: color)),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            hasSplit ? 'F ${e.femaleQuantityKg ?? 0} kg · M ${e.maleQuantityKg ?? 0} kg' : '${e.quantityKg} kg (non ventilé)',
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 11.5),
          ),
        ],
      ),
    );
  }

  /// Cumul de consommation d'une salle, par aliment (F/M) — s'incrémente automatiquement à
  /// chaque rapport validé, jamais retouché par ce rapport-ci seul : distinct de
  /// _consumptionBlock qui n'affiche que ce qui a été saisi aujourd'hui.
  Widget _consumptionCumulBlock(String roomName) {
    final entries = report.aliment.cumulativeConsumptionByRoom
        .where((c) => c.roomName == roomName && (c.femaleKg > 0 || c.maleKg > 0))
        .toList();
    if (entries.isEmpty) return const SizedBox.shrink();
    final colors = _alimentColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(roomName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final e in entries) _cumulAlimentCard(e, colors[e.formulaId ?? e.formulaName ?? '?']!),
            ],
          ),
        ],
      ),
    );
  }

  Widget _cumulAlimentCard(RoomFeedConsumptionCumul e, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
              const SizedBox(width: 6),
              Text(e.formulaName ?? 'Aliment non renseigné', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 12, color: color)),
            ],
          ),
          const SizedBox(height: 4),
          Text('F ${e.femaleKg} kg · M ${e.maleKg} kg', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 11.5)),
        ],
      ),
    );
  }

  Widget _productionBlock(String roomName) {
    final p = _productionFor(roomName);
    if (p == null || (p.oac == 0 && p.po == 0 && p.dj == 0 && p.cas == 0 && p.sal == 0)) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          children: [
            Expanded(child: Text(roomName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13))),
            Text('—', style: TextStyle(color: Colors.grey.shade400, fontSize: 12.5)),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(roomName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          const SizedBox(height: 4),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              _prodMetric('OAC', '${p.oac}'),
              _prodMetric('PO', '${p.po}'),
              _prodMetric('DJ', '${p.dj}'),
              _prodMetric('CAS', '${p.cas}'),
              _prodMetric('SAL', '${p.sal}'),
              _prodMetric('Total œufs', '${p.oac + p.po + p.dj + p.cas + p.sal}'),
              _prodMetric('Taux de ponte', '${p.tpPercent.toStringAsFixed(1)}%'),
              _prodMetric('%DE', '${p.dePercent.toStringAsFixed(1)}%'),
              if (p.ecartPercent != null) _prodMetric('Écart', '${p.ecartPercent!.toStringAsFixed(1)}%'),
              _prodMetric('Cumul OAC', '${p.cumulativeOac}'),
              _prodMetric('Cumul PO', '${p.cumulativePo}'),
              _prodMetric('Cumul DJ', '${p.cumulativeDj}'),
              _prodMetric('Cumul CAS', '${p.cumulativeCas}'),
              _prodMetric('Cumul SAL', '${p.cumulativeSal}'),
            ],
          ),
        ],
      ),
    );
  }

  Widget _prodMetric(String label, String value) {
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '$label ', style: TextStyle(color: Colors.grey.shade500, fontSize: 11)),
          TextSpan(text: value, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 11.5)),
        ],
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(child: Text(label, style: TextStyle(color: Colors.grey.shade600, fontSize: 12.5))),
            Text(value, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
          ],
        ),
      );

  /// Même ligne que _row, mais la valeur ressort en rouge et plus grande — pour le chiffre
  /// qu'on doit voir en premier en ouvrant la carte Mortalité.
  Widget _rowHighlight(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(child: Text(label, style: TextStyle(color: Colors.grey.shade600, fontSize: 12.5))),
            Text(value, style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15, color: Colors.red.shade700)),
          ],
        ),
      );
}
