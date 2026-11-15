import '../utils/cameroon_time.dart';
import 'lot_headcount.dart';

class SexCount {
  final int femaleCount;
  final int maleCount;

  SexCount({this.femaleCount = 0, this.maleCount = 0});

  Map<String, dynamic> toMap() => {
    'femaleCount': femaleCount,
    'maleCount': maleCount,
  };

  factory SexCount.fromMap(Map<String, dynamic>? map) {
    if (map == null) return SexCount();
    return SexCount(
      femaleCount: (map['femaleCount'] as num?)?.toInt() ?? 0,
      maleCount: (map['maleCount'] as num?)?.toInt() ?? 0,
    );
  }
}

class DailyReportFeedReceivedItem {
  final String deliveryId;
  final String formulaName;
  final double quantity;

  DailyReportFeedReceivedItem({
    required this.deliveryId,
    required this.formulaName,
    required this.quantity,
  });

  factory DailyReportFeedReceivedItem.fromMap(Map<String, dynamic> map) {
    return DailyReportFeedReceivedItem(
      deliveryId: map['deliveryId'] as String? ?? '',
      formulaName: map['formulaName'] as String? ?? '',
      quantity: (map['quantity'] as num?)?.toDouble() ?? 0,
    );
  }
}

class RoomConsumptionEntry {
  final String roomName;
  final String? formulaId;
  final String? formulaName;
  final double quantityKg; // total F+M, toujours recalculé côté serveur
  // null = pas encore ventilé par sexe (rapport antérieur à cette fonctionnalité) ; 0 =
  // ventilé, mais aucune quantité saisie pour ce sexe. Distinction importante à l'affichage.
  final double? femaleQuantityKg;
  final double? maleQuantityKg;

  RoomConsumptionEntry({
    required this.roomName,
    this.formulaId,
    this.formulaName,
    this.quantityKg = 0,
    this.femaleQuantityKg,
    this.maleQuantityKg,
  });

  Map<String, dynamic> toMap() => {
    'roomName': roomName,
    'formulaId': formulaId,
    'formulaName': formulaName,
    'quantityKg': quantityKg,
    'femaleQuantityKg': femaleQuantityKg,
    'maleQuantityKg': maleQuantityKg,
  };

  factory RoomConsumptionEntry.fromMap(Map<String, dynamic> map) {
    return RoomConsumptionEntry(
      roomName: map['roomName'] as String? ?? '',
      formulaId: map['formulaId'] as String?,
      formulaName: map['formulaName'] as String?,
      quantityKg: (map['quantityKg'] as num?)?.toDouble() ?? 0,
      femaleQuantityKg: (map['femaleQuantityKg'] as num?)?.toDouble(),
      maleQuantityKg: (map['maleQuantityKg'] as num?)?.toDouble(),
    );
  }

  RoomConsumptionEntry copyWith({
    String? formulaId,
    String? formulaName,
    double? femaleQuantityKg,
    double? maleQuantityKg,
  }) {
    final f = femaleQuantityKg ?? this.femaleQuantityKg ?? 0;
    final m = maleQuantityKg ?? this.maleQuantityKg ?? 0;
    return RoomConsumptionEntry(
      roomName: roomName,
      formulaId: formulaId ?? this.formulaId,
      formulaName: formulaName ?? this.formulaName,
      quantityKg: f + m,
      femaleQuantityKg: f,
      maleQuantityKg: m,
    );
  }
}

/// Cumul de consommation pour une salle + un aliment donnés (F/M) — au niveau de la salle,
/// pas de chaque entrée du jour (une salle peut consommer plusieurs aliments le même jour) :
/// calculé serveur uniquement, continue la chaîne des rapports précédents (voir RoomFeedCumul
/// côté backend).
class RoomFeedConsumptionCumul {
  final String roomName;
  final String? formulaId;
  final String? formulaName;
  final double femaleKg;
  final double maleKg;

  RoomFeedConsumptionCumul({
    required this.roomName,
    this.formulaId,
    this.formulaName,
    this.femaleKg = 0,
    this.maleKg = 0,
  });

  factory RoomFeedConsumptionCumul.fromMap(Map<String, dynamic> map) {
    return RoomFeedConsumptionCumul(
      roomName: map['roomName'] as String? ?? '',
      formulaId: map['formulaId'] as String?,
      formulaName: map['formulaName'] as String?,
      femaleKg: (map['femaleKg'] as num?)?.toDouble() ?? 0,
      maleKg: (map['maleKg'] as num?)?.toDouble() ?? 0,
    );
  }
}

class DailyReportAliment {
  final double receivedTotalKg;
  final List<DailyReportFeedReceivedItem> receivedDetail;
  final List<RoomConsumptionEntry> consumptionByRoom;
  final List<RoomFeedConsumptionCumul> cumulativeConsumptionByRoom;
  final double totalConsumedKg;
  final double stockBeforeKg;
  final double stockAfterKg;
  final double? securityStockDays;

  DailyReportAliment({
    this.receivedTotalKg = 0,
    this.receivedDetail = const [],
    this.consumptionByRoom = const [],
    this.cumulativeConsumptionByRoom = const [],
    this.totalConsumedKg = 0,
    this.stockBeforeKg = 0,
    this.stockAfterKg = 0,
    this.securityStockDays,
  });

  /// receivedDetail a une entrée par livraison reçue (traçabilité), donc le même aliment
  /// apparaît plusieurs fois si plusieurs camions livrent la même formule le même jour —
  /// regroupé ici par aliment pour l'affichage ("Reçu aujourd'hui"), jamais pour le calcul.
  Map<String, double> get receivedTotalsByFormula {
    final totals = <String, double>{};
    for (final d in receivedDetail) {
      totals[d.formulaName] = (totals[d.formulaName] ?? 0) + d.quantity;
    }
    return totals;
  }

  factory DailyReportAliment.fromMap(Map<String, dynamic>? map) {
    if (map == null) return DailyReportAliment();
    return DailyReportAliment(
      receivedTotalKg: (map['receivedTotalKg'] as num?)?.toDouble() ?? 0,
      receivedDetail: (map['receivedDetail'] as List<dynamic>? ?? [])
          .map((d) => DailyReportFeedReceivedItem.fromMap(d as Map<String, dynamic>))
          .toList(),
      consumptionByRoom: (map['consumptionByRoom'] as List<dynamic>? ?? [])
          .map((c) => RoomConsumptionEntry.fromMap(c as Map<String, dynamic>))
          .toList(),
      cumulativeConsumptionByRoom: (map['cumulativeConsumptionByRoom'] as List<dynamic>? ?? [])
          .map((c) => RoomFeedConsumptionCumul.fromMap(c as Map<String, dynamic>))
          .toList(),
      totalConsumedKg: (map['totalConsumedKg'] as num?)?.toDouble() ?? 0,
      stockBeforeKg: (map['stockBeforeKg'] as num?)?.toDouble() ?? 0,
      stockAfterKg: (map['stockAfterKg'] as num?)?.toDouble() ?? 0,
      securityStockDays: (map['securityStockDays'] as num?)?.toDouble(),
    );
  }
}

class DailyReportMortality {
  final List<RoomHeadcount> byRoom;
  final SexCount clinic;
  final int totalFemale;
  final int totalMale;
  // Cumul par salle et par sexe (voir RoomHeadcount, réutilisé tel quel) — le total ferme
  // ci-dessous (cumulativeFemale/Male) en est toujours la somme + la clinique.
  final List<RoomHeadcount> cumulativeByRoom;
  final int cumulativeClinicFemale;
  final int cumulativeClinicMale;
  final int cumulativeFemale;
  final int cumulativeMale;
  final double? rateFemalePercent;
  final double? rateMalePercent;
  // Effectif initial du lot (base des taux) — null sur un rapport pas encore recalculé
  // depuis l'ajout de ce champ côté serveur.
  final int? initialTotalFemale;
  final int? initialTotalMale;

  DailyReportMortality({
    this.byRoom = const [],
    SexCount? clinic,
    this.totalFemale = 0,
    this.totalMale = 0,
    this.cumulativeByRoom = const [],
    this.cumulativeClinicFemale = 0,
    this.cumulativeClinicMale = 0,
    this.cumulativeFemale = 0,
    this.cumulativeMale = 0,
    this.rateFemalePercent,
    this.rateMalePercent,
    this.initialTotalFemale,
    this.initialTotalMale,
  }) : clinic = clinic ?? SexCount();

  factory DailyReportMortality.fromMap(Map<String, dynamic>? map) {
    if (map == null) return DailyReportMortality();
    return DailyReportMortality(
      byRoom: (map['byRoom'] as List<dynamic>? ?? [])
          .map((r) => RoomHeadcount.fromMap(r as Map<String, dynamic>))
          .toList(),
      clinic: SexCount.fromMap(map['clinic'] as Map<String, dynamic>?),
      totalFemale: (map['totalFemale'] as num?)?.toInt() ?? 0,
      totalMale: (map['totalMale'] as num?)?.toInt() ?? 0,
      cumulativeByRoom: (map['cumulativeByRoom'] as List<dynamic>? ?? [])
          .map((r) => RoomHeadcount.fromMap(r as Map<String, dynamic>))
          .toList(),
      cumulativeClinicFemale: (map['cumulativeClinicFemale'] as num?)?.toInt() ?? 0,
      cumulativeClinicMale: (map['cumulativeClinicMale'] as num?)?.toInt() ?? 0,
      cumulativeFemale: (map['cumulativeFemale'] as num?)?.toInt() ?? 0,
      cumulativeMale: (map['cumulativeMale'] as num?)?.toInt() ?? 0,
      rateFemalePercent: (map['rateFemalePercent'] as num?)?.toDouble(),
      rateMalePercent: (map['rateMalePercent'] as num?)?.toDouble(),
      initialTotalFemale: (map['initialTotalFemale'] as num?)?.toInt(),
      initialTotalMale: (map['initialTotalMale'] as num?)?.toInt(),
    );
  }
}

/// Déplacement de sujets d'une salle à une autre du même bâtiment, le même jour — jamais
/// entre deux fermes. N'affecte que endCounts (start - mortalité - sorti + entré).
class RoomTransferEntry {
  final String fromRoom;
  final String toRoom;
  final int femaleCount;
  final int maleCount;

  RoomTransferEntry({required this.fromRoom, required this.toRoom, this.femaleCount = 0, this.maleCount = 0});

  Map<String, dynamic> toMap() => {
    'fromRoom': fromRoom,
    'toRoom': toRoom,
    'femaleCount': femaleCount,
    'maleCount': maleCount,
  };

  factory RoomTransferEntry.fromMap(Map<String, dynamic> map) {
    return RoomTransferEntry(
      fromRoom: map['fromRoom'] as String? ?? '',
      toRoom: map['toRoom'] as String? ?? '',
      femaleCount: (map['femaleCount'] as num?)?.toInt() ?? 0,
      maleCount: (map['maleCount'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Visite reçue sur la ferme ce jour-là (vétérinaire, technicien, client…) — registre de
/// biosécurité, saisie libre par le rédacteur.
class VisitEntry {
  final String name;
  final String? organization; // qualité / structure
  final String? purpose; // motif
  final String? time; // heure d'arrivée "HH:mm"

  VisitEntry({required this.name, this.organization, this.purpose, this.time});

  Map<String, dynamic> toMap() => {
    'name': name,
    'organization': organization,
    'purpose': purpose,
    'time': time,
  };

  factory VisitEntry.fromMap(Map<String, dynamic> map) {
    return VisitEntry(
      name: map['name'] as String? ?? '',
      organization: map['organization'] as String?,
      purpose: map['purpose'] as String?,
      time: map['time'] as String?,
    );
  }

  /// « Vétérinaire · Vaccination · 09:30 » — les parties vides sont omises.
  String get details => [
    if (organization != null && organization!.trim().isNotEmpty) organization!.trim(),
    if (purpose != null && purpose!.trim().isNotEmpty) purpose!.trim(),
    if (time != null && time!.trim().isNotEmpty) time!.trim(),
  ].join(' · ');
}

/// Sortie de sujets (vente, réforme…) saisie dans le rapport : une salle, un motif (référentiel
/// admin, nom dénormalisé), un effectif par sexe. Fait baisser endCounts comme la mortalité,
/// sans entrer dans le taux de mortalité.
class RoomExitEntry {
  final String roomName;
  final String reasonId;
  final String reasonName;
  final int femaleCount;
  final int maleCount;

  RoomExitEntry({
    required this.roomName,
    required this.reasonId,
    required this.reasonName,
    this.femaleCount = 0,
    this.maleCount = 0,
  });

  RoomExitEntry copyWith({String? roomName, String? reasonId, String? reasonName, int? femaleCount, int? maleCount}) =>
      RoomExitEntry(
        roomName: roomName ?? this.roomName,
        reasonId: reasonId ?? this.reasonId,
        reasonName: reasonName ?? this.reasonName,
        femaleCount: femaleCount ?? this.femaleCount,
        maleCount: maleCount ?? this.maleCount,
      );

  Map<String, dynamic> toMap() => {
    'roomName': roomName,
    'reasonId': reasonId,
    'reasonName': reasonName,
    'femaleCount': femaleCount,
    'maleCount': maleCount,
  };

  factory RoomExitEntry.fromMap(Map<String, dynamic> map) {
    return RoomExitEntry(
      roomName: map['roomName'] as String? ?? '',
      reasonId: map['reasonId'] as String? ?? '',
      reasonName: map['reasonName'] as String? ?? '',
      femaleCount: (map['femaleCount'] as num?)?.toInt() ?? 0,
      maleCount: (map['maleCount'] as num?)?.toInt() ?? 0,
    );
  }
}

/// Cumul des sorties d'un motif sur le lot (toutes salles), par sexe — calculé serveur.
class ExitCumulRow {
  final String reasonId;
  final String reasonName;
  final int femaleCount;
  final int maleCount;

  ExitCumulRow({required this.reasonId, required this.reasonName, this.femaleCount = 0, this.maleCount = 0});

  factory ExitCumulRow.fromMap(Map<String, dynamic> map) {
    return ExitCumulRow(
      reasonId: map['reasonId'] as String? ?? '',
      reasonName: map['reasonName'] as String? ?? '',
      femaleCount: (map['femaleCount'] as num?)?.toInt() ?? 0,
      maleCount: (map['maleCount'] as num?)?.toInt() ?? 0,
    );
  }
}

class RoomProduction {
  final String roomName;
  final int oac;
  final int po;
  final int dj;
  final int cas;
  final int sal;
  final double tpPercent;
  final double? ecartPercent;
  /// Déclassés = PO + DJ + CAS + SAL (tout sauf OAC).
  int get declassed => po + dj + cas + sal;
  /// %DE = déclassés / total des œufs de la salle. Calculé ici depuis les comptes bruts pour
  /// que les rapports déjà figés (en attente / validés) affichent aussi la bonne valeur.
  double get dePercent {
    final total = oac + declassed;
    return total > 0 ? declassed / total * 100 : 0;
  }
  final int cumulativeOac;
  final int cumulativePo;
  final int cumulativeDj;
  final int cumulativeCas;
  final int cumulativeSal;

  RoomProduction({
    required this.roomName,
    this.oac = 0,
    this.po = 0,
    this.dj = 0,
    this.cas = 0,
    this.sal = 0,
    this.tpPercent = 0,
    this.ecartPercent,
    this.cumulativeOac = 0,
    this.cumulativePo = 0,
    this.cumulativeDj = 0,
    this.cumulativeCas = 0,
    this.cumulativeSal = 0,
  });

  Map<String, dynamic> toMap() => {
    'roomName': roomName,
    'oac': oac,
    'po': po,
    'dj': dj,
    'cas': cas,
    'sal': sal,
    // Champs AUTO tolérés en écriture mais toujours recalculés côté serveur.
    'tpPercent': tpPercent,
    'ecartPercent': ecartPercent,
    'dePercent': dePercent,
    'cumulativeOac': cumulativeOac,
    'cumulativePo': cumulativePo,
    'cumulativeDj': cumulativeDj,
    'cumulativeCas': cumulativeCas,
    'cumulativeSal': cumulativeSal,
  };

  factory RoomProduction.fromMap(Map<String, dynamic> map) {
    return RoomProduction(
      roomName: map['roomName'] as String? ?? '',
      oac: (map['oac'] as num?)?.toInt() ?? 0,
      po: (map['po'] as num?)?.toInt() ?? 0,
      dj: (map['dj'] as num?)?.toInt() ?? 0,
      cas: (map['cas'] as num?)?.toInt() ?? 0,
      sal: (map['sal'] as num?)?.toInt() ?? 0,
      tpPercent: (map['tpPercent'] as num?)?.toDouble() ?? 0,
      ecartPercent: (map['ecartPercent'] as num?)?.toDouble(),
      cumulativeOac: (map['cumulativeOac'] as num?)?.toInt() ?? 0,
      cumulativePo: (map['cumulativePo'] as num?)?.toInt() ?? 0,
      cumulativeDj: (map['cumulativeDj'] as num?)?.toInt() ?? 0,
      cumulativeCas: (map['cumulativeCas'] as num?)?.toInt() ?? 0,
      cumulativeSal: (map['cumulativeSal'] as num?)?.toInt() ?? 0,
    );
  }

  RoomProduction copyWith({
    int? oac,
    int? po,
    int? dj,
    int? cas,
    int? sal,
  }) => RoomProduction(
    roomName: roomName,
    oac: oac ?? this.oac,
    po: po ?? this.po,
    dj: dj ?? this.dj,
    cas: cas ?? this.cas,
    sal: sal ?? this.sal,
    tpPercent: tpPercent,
    ecartPercent: ecartPercent,
    cumulativeOac: cumulativeOac,
    cumulativePo: cumulativePo,
    cumulativeDj: cumulativeDj,
    cumulativeCas: cumulativeCas,
    cumulativeSal: cumulativeSal,
  );
}

class TreatmentEntry {
  final String referenceId;
  final String type;
  final String name;
  final String? dose;
  final DateTime? date;

  TreatmentEntry({
    required this.referenceId,
    required this.type,
    required this.name,
    this.dose,
    this.date,
  });

  Map<String, dynamic> toMap() => {
    'referenceId': referenceId,
    'type': type,
    'name': name,
    'dose': dose,
    'date': date?.toIso8601String(),
  };

  factory TreatmentEntry.fromMap(Map<String, dynamic> map) {
    return TreatmentEntry(
      referenceId: map['referenceId'] as String? ?? '',
      type: map['type'] as String? ?? '',
      name: map['name'] as String? ?? '',
      dose: map['dose'] as String?,
      date: parseCameroonTime(map['date']?.toString()),
    );
  }
}

class StaffStatusEntry {
  final String staffId;
  final String name;
  final String status; // present | repos | absent | malade | permission

  StaffStatusEntry({
    required this.staffId,
    required this.name,
    this.status = 'present',
  });

  Map<String, dynamic> toMap() => {
    'staffId': staffId,
    'name': name,
    'status': status,
  };

  factory StaffStatusEntry.fromMap(Map<String, dynamic> map) {
    return StaffStatusEntry(
      staffId: map['staffId'] as String? ?? '',
      name: map['name'] as String? ?? '',
      status: map['status'] as String? ?? 'present',
    );
  }

  StaffStatusEntry copyWith({String? status}) => StaffStatusEntry(
    staffId: staffId,
    name: name,
    status: status ?? this.status,
  );
}

const kEditableReportStatuses = {'brouillon', 'a_corriger'};

/// Stock d'aliment restant d'UN aliment (photo prise à la validation du rapport).
class FeedStockItem {
  final String formulaName;
  final double quantityKg;

  FeedStockItem({required this.formulaName, this.quantityKg = 0});

  factory FeedStockItem.fromMap(Map<String, dynamic> map) => FeedStockItem(
        formulaName: map['formulaName'] as String? ?? '',
        quantityKg: (map['quantityKg'] as num?)?.toDouble() ?? 0,
      );
}

/// Une expédition d'œufs faite ce jour-là (destination = couvoir), recopiée dans le rapport.
class ReportEggShipment {
  final String hatcheryName;
  final int oac;
  final int po;
  final int dj;
  final int cas;
  final int sal;
  final String status; // 'valide' | 'en_attente_validation'

  ReportEggShipment({
    required this.hatcheryName,
    this.oac = 0,
    this.po = 0,
    this.dj = 0,
    this.cas = 0,
    this.sal = 0,
    this.status = 'valide',
  });

  int get total => oac + po + dj + cas + sal;
  bool get isPending => status == 'en_attente_validation';

  factory ReportEggShipment.fromMap(Map<String, dynamic> map) => ReportEggShipment(
        hatcheryName: map['hatcheryName'] as String? ?? '',
        oac: (map['oacCount'] as num?)?.toInt() ?? 0,
        po: (map['poCount'] as num?)?.toInt() ?? 0,
        dj: (map['djCount'] as num?)?.toInt() ?? 0,
        cas: (map['casCount'] as num?)?.toInt() ?? 0,
        sal: (map['salCount'] as num?)?.toInt() ?? 0,
        status: map['status'] as String? ?? 'valide',
      );
}

Map<String, int> _intMap(dynamic raw) {
  if (raw is! Map) return const {};
  return {for (final e in raw.entries) e.key.toString(): (e.value as num?)?.toInt() ?? 0};
}

class FarmDailyReport {
  final String id;
  final String farmId;
  final String farmName;
  final String date; // "YYYY-MM-DD"
  final String? lotNumber;
  final int? ageDays;
  final int? ageWeeks;
  final List<RoomHeadcount> startCounts;
  final SexCount clinicStart;
  final DailyReportAliment aliment;
  final DailyReportMortality mortality;
  final List<RoomTransferEntry> transfers;
  final List<RoomExitEntry> exits;
  final List<ExitCumulRow> exitsCumulative;
  final List<RoomHeadcount> endCounts;
  final SexCount clinicEnd;
  final List<RoomProduction> production;
  final double? waterLiters;
  final List<TreatmentEntry> treatments;
  final List<StaffStatusEntry> staffStatuses;
  final List<VisitEntry> visits;
  final String? observation;
  // Stock d'œufs GLOBAL du bâtiment (clés oac/po/dj/cas/sal) : brut jusqu'à ce rapport ; expédié et
  // restant ne sont renseignés qu'à la validation (vides sur un ancien rapport validé).
  final Map<String, int> eggStock;
  final Map<String, int> eggStockShipped;
  final Map<String, int> eggStockRemaining;
  final List<FeedStockItem> feedStockQuantities;
  // Expéditions d'œufs faites ce jour-là (avec destination).
  final List<ReportEggShipment> eggShipments;
  final String status;
  final DateTime? submittedAt;
  final String? submittedBy;
  final DateTime? validatedAt;
  final String? validatedBy;
  final String? rejectionReason;
  final List<RejectionFlag> rejectionFlags;
  final DateTime? rejectedAt;
  final String? rejectedBy;

  FarmDailyReport({
    required this.id,
    required this.farmId,
    required this.farmName,
    required this.date,
    this.lotNumber,
    this.ageDays,
    this.ageWeeks,
    this.startCounts = const [],
    SexCount? clinicStart,
    DailyReportAliment? aliment,
    DailyReportMortality? mortality,
    this.transfers = const [],
    this.exits = const [],
    this.exitsCumulative = const [],
    this.endCounts = const [],
    SexCount? clinicEnd,
    this.production = const [],
    this.waterLiters,
    this.treatments = const [],
    this.staffStatuses = const [],
    this.visits = const [],
    this.observation,
    this.eggStock = const {},
    this.eggStockShipped = const {},
    this.eggStockRemaining = const {},
    this.feedStockQuantities = const [],
    this.eggShipments = const [],
    this.status = 'brouillon',
    this.submittedAt,
    this.submittedBy,
    this.validatedAt,
    this.validatedBy,
    this.rejectionReason,
    this.rejectionFlags = const [],
    this.rejectedAt,
    this.rejectedBy,
  }) : clinicStart = clinicStart ?? SexCount(),
       clinicEnd = clinicEnd ?? SexCount(),
       aliment = aliment ?? DailyReportAliment(),
       mortality = mortality ?? DailyReportMortality();

  bool get isEditable => kEditableReportStatuses.contains(status);

  /// %DE du jour, toutes salles confondues : (PO + DJ + CAS + SAL) / tous les œufs. null si aucun œuf.
  double? get declassedPercent {
    final declassed = production.fold<int>(0, (a, p) => a + p.declassed);
    final total = production.fold<int>(0, (a, p) => a + p.oac) + declassed;
    return total > 0 ? declassed / total * 100 : null;
  }

  /// Taux de ponte du jour, toutes salles confondues (tous les œufs du jour / effectif femelles
  /// au début de ce jour, en %) — même formule que BuildingTrackingItem.layingRatePercent (Suivi
  /// Bâtiment), recalculée ici pour l'afficher dans le récapitulatif du rapport lui-même
  /// (rédacteur avant envoi, validateur avant validation), pas seulement dans Suivi Bâtiment.
  /// null tant qu'aucune femelle n'est déclarée en début de journée (division évitée plutôt
  /// que masquée par un 0 trompeur).
  double? get layingRatePercent {
    // Tous les œufs produits (OAC + PO + DJ + CAS + SAL) / femelles au début de la journée.
    final totalEggs = production.fold<int>(0, (a, p) => a + p.oac + p.po + p.dj + p.cas + p.sal);
    final totalStartFemale = startCounts.fold<int>(0, (a, r) => a + r.femaleCount);
    return totalStartFemale > 0 ? totalEggs / totalStartFemale * 100 : null;
  }

  String get statusLabel => switch (status) {
    'brouillon' => 'À compléter',
    'en_attente_validation' => 'En attente de validation',
    'a_corriger' => 'À corriger',
    'valide' => 'Validé',
    _ => status,
  };

  factory FarmDailyReport.fromMap(Map<String, dynamic> map) {
    return FarmDailyReport(
      id: map['_id'] as String,
      farmId: map['farmId'] as String? ?? '',
      farmName: map['farmName'] as String? ?? '',
      date: map['date'] as String? ?? '',
      lotNumber: map['lotNumber'] as String?,
      ageDays: (map['ageDays'] as num?)?.toInt(),
      ageWeeks: (map['ageWeeks'] as num?)?.toInt(),
      startCounts: (map['startCounts'] as List<dynamic>? ?? [])
          .map((r) => RoomHeadcount.fromMap(r as Map<String, dynamic>))
          .toList(),
      clinicStart: SexCount.fromMap(map['clinicStart'] as Map<String, dynamic>?),
      aliment: DailyReportAliment.fromMap(map['aliment'] as Map<String, dynamic>?),
      mortality: DailyReportMortality.fromMap(map['mortality'] as Map<String, dynamic>?),
      transfers: (map['transfers'] as List<dynamic>? ?? [])
          .map((t) => RoomTransferEntry.fromMap(t as Map<String, dynamic>))
          .toList(),
      exits: (map['exits'] as List<dynamic>? ?? [])
          .map((e) => RoomExitEntry.fromMap(e as Map<String, dynamic>))
          .toList(),
      exitsCumulative: (map['exitsCumulative'] as List<dynamic>? ?? [])
          .map((e) => ExitCumulRow.fromMap(e as Map<String, dynamic>))
          .toList(),
      endCounts: (map['endCounts'] as List<dynamic>? ?? [])
          .map((r) => RoomHeadcount.fromMap(r as Map<String, dynamic>))
          .toList(),
      clinicEnd: SexCount.fromMap(map['clinicEnd'] as Map<String, dynamic>?),
      production: (map['production'] as List<dynamic>? ?? [])
          .map((p) => RoomProduction.fromMap(p as Map<String, dynamic>))
          .toList(),
      waterLiters: (map['waterLiters'] as num?)?.toDouble(),
      treatments: (map['treatments'] as List<dynamic>? ?? [])
          .map((t) => TreatmentEntry.fromMap(t as Map<String, dynamic>))
          .toList(),
      staffStatuses: (map['staffStatuses'] as List<dynamic>? ?? [])
          .map((s) => StaffStatusEntry.fromMap(s as Map<String, dynamic>))
          .toList(),
      visits: (map['visits'] as List<dynamic>? ?? [])
          .map((v) => VisitEntry.fromMap(v as Map<String, dynamic>))
          .toList(),
      observation: map['observation'] as String?,
      eggStock: _intMap(map['eggStock']),
      eggStockShipped: _intMap(map['eggStockShipped']),
      eggStockRemaining: _intMap(map['eggStockRemaining']),
      feedStockQuantities: (map['feedStockQuantities'] as List<dynamic>? ?? [])
          .map((q) => FeedStockItem.fromMap(q as Map<String, dynamic>))
          .toList(),
      eggShipments: (map['eggShipments'] as List<dynamic>? ?? [])
          .map((e) => ReportEggShipment.fromMap(e as Map<String, dynamic>))
          .toList(),
      status: map['status'] as String? ?? 'brouillon',
      submittedAt: parseCameroonTime(map['submittedAt']?.toString()),
      submittedBy: map['submittedBy'] as String?,
      validatedAt: parseCameroonTime(map['validatedAt']?.toString()),
      validatedBy: map['validatedBy'] as String?,
      rejectionReason: map['rejectionReason'] as String?,
      rejectionFlags: (map['rejectionFlags'] as List<dynamic>? ?? [])
          .map((f) => RejectionFlag.fromMap(f as Map<String, dynamic>))
          .toList(),
      rejectedAt: parseCameroonTime(map['rejectedAt']?.toString()),
      rejectedBy: map['rejectedBy'] as String?,
    );
  }
}

/// Un endroit précis du rapport que le validateur pointe comme à corriger (ex : salle 1 /
/// PO) — en plus du motif texte libre, pour que le rédacteur sache exactement quoi revoir
/// sans avoir à deviner à partir d'une phrase générique. roomName=null = pas lié à une salle
/// (eau, traitements, personnel, observation, transferts).
class RejectionFlag {
  final String? roomName;
  final String field;
  final String label;

  RejectionFlag({this.roomName, required this.field, required this.label});

  Map<String, dynamic> toMap() => {
    'roomName': roomName,
    'field': field,
    'label': label,
  };

  factory RejectionFlag.fromMap(Map<String, dynamic> map) {
    return RejectionFlag(
      roomName: map['roomName'] as String?,
      field: map['field'] as String? ?? '',
      label: map['label'] as String? ?? '',
    );
  }
}

class FarmReportOverviewItem {
  final String farmId;
  final String farmName;
  final String? lotNumber;
  final String? reportId;
  final String status;

  FarmReportOverviewItem({
    required this.farmId,
    required this.farmName,
    this.lotNumber,
    this.reportId,
    this.status = 'non_fait',
  });

  String get statusLabel => switch (status) {
    'non_fait' => 'Non fait',
    'brouillon' => 'En cours',
    'en_attente_validation' => 'En attente',
    'a_corriger' => 'Renvoyé',
    'valide' => 'Validé',
    _ => status,
  };

  factory FarmReportOverviewItem.fromMap(Map<String, dynamic> map) {
    return FarmReportOverviewItem(
      farmId: map['farmId'] as String? ?? '',
      farmName: map['farmName'] as String? ?? '',
      lotNumber: map['lotNumber'] as String?,
      reportId: map['reportId'] as String?,
      status: map['status'] as String? ?? 'non_fait',
    );
  }
}

class FarmReportOverview {
  final String date;
  final List<FarmReportOverviewItem> farms;

  FarmReportOverview({required this.date, required this.farms});

  factory FarmReportOverview.fromMap(Map<String, dynamic> map) {
    return FarmReportOverview(
      date: map['date'] as String? ?? '',
      farms: (map['farms'] as List<dynamic>? ?? [])
          .map((f) => FarmReportOverviewItem.fromMap(f as Map<String, dynamic>))
          .toList(),
    );
  }
}
