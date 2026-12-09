// Modèles du module « Stock matériel » (routes /stock/* du backend).

double _d(dynamic v) => (v as num?)?.toDouble() ?? 0;
double? _dn(dynamic v) => (v as num?)?.toDouble();

class StockCategory {
  final String id;
  final String key; // vaccins | medicaments | materiel | (catégories ajoutées)
  final String name;
  final String icon;
  final bool requiresFridge;
  final bool perishableDefault;
  final bool isActive;
  final int itemsCount;

  StockCategory({
    required this.id,
    required this.key,
    required this.name,
    required this.icon,
    required this.requiresFridge,
    required this.perishableDefault,
    this.isActive = true,
    this.itemsCount = 0,
  });

  factory StockCategory.fromMap(Map<String, dynamic> m) => StockCategory(
    id: m['_id'] as String,
    key: m['key'] as String? ?? '',
    name: m['name'] as String? ?? '?',
    icon: m['icon'] as String? ?? '📦',
    requiresFridge: m['requiresFridge'] == true,
    perishableDefault: m['perishableDefault'] == true,
    isActive: m['isActive'] != false,
    itemsCount: (m['itemsCount'] as num?)?.toInt() ?? 0,
  );
}

/// Unité de suivi (flacon, boîte, pièce…) : liste gérée dans le Paramétrage.
class StockUnit {
  final String id;
  final String name;
  final bool isActive;
  final int itemsCount;

  StockUnit({required this.id, required this.name, this.isActive = true, this.itemsCount = 0});

  factory StockUnit.fromMap(Map<String, dynamic> m) => StockUnit(
    id: m['_id'] as String,
    name: m['name'] as String? ?? '?',
    isActive: m['isActive'] != false,
    itemsCount: (m['itemsCount'] as num?)?.toInt() ?? 0,
  );
}

/// Chauffeur (liste gérée dans le Paramétrage), noté sur chaque livraison.
class StockDriver {
  final String id;
  final String name;
  final String? phone;
  final String? note;
  final bool isActive;
  final int deliveriesCount;

  StockDriver({
    required this.id,
    required this.name,
    this.phone,
    this.note,
    this.isActive = true,
    this.deliveriesCount = 0,
  });

  factory StockDriver.fromMap(Map<String, dynamic> m) => StockDriver(
    id: m['_id'] as String,
    name: m['name'] as String? ?? '?',
    phone: m['phone'] as String?,
    note: m['note'] as String?,
    isActive: m['isActive'] != false,
    deliveriesCount: (m['deliveriesCount'] as num?)?.toInt() ?? 0,
  );
}

/// Lieu de stockage : un magasin, ou un frigo (rangé dans un magasin, n'accepte que les
/// catégories « frigo obligatoire »).
class StockLocation {
  final String id;
  final String name;
  final String type; // magasin | frigo
  final String? parentId;
  final String? parentName;
  final String? note;
  final double? tempMin;
  final double? tempMax;
  final String? readingHour; // « 22:00 »
  final bool isActive;
  final int lotsCount;
  final int itemsCount;
  final int fridgesCount;

  StockLocation({
    required this.id,
    required this.name,
    required this.type,
    this.parentId,
    this.parentName,
    this.note,
    this.tempMin,
    this.tempMax,
    this.readingHour,
    this.isActive = true,
    this.lotsCount = 0,
    this.itemsCount = 0,
    this.fridgesCount = 0,
  });

  bool get isFridge => type == 'frigo';

  factory StockLocation.fromMap(Map<String, dynamic> m) => StockLocation(
    id: m['_id'] as String,
    name: m['name'] as String? ?? '?',
    type: m['type'] as String? ?? 'magasin',
    parentId: m['parentId'] as String?,
    parentName: m['parentName'] as String?,
    note: m['note'] as String?,
    tempMin: _dn(m['tempMin']),
    tempMax: _dn(m['tempMax']),
    readingHour: m['readingHour'] as String?,
    isActive: m['isActive'] != false,
    lotsCount: (m['lotsCount'] as num?)?.toInt() ?? 0,
    itemsCount: (m['itemsCount'] as num?)?.toInt() ?? 0,
    fridgesCount: (m['fridgesCount'] as num?)?.toInt() ?? 0,
  );
}

/// Article du stock (fiche article), avec son stock calculé par le serveur.
class StockItem {
  final String id;
  final String name;
  final String categoryId;
  final String? categoryName;
  final String? categoryIcon;
  final bool requiresFridge;
  final String? unitId;
  final String unit; // nom de l'unité (copie tenue à jour par le serveur)
  final int? dosesPerUnit;
  final double minThreshold;
  final bool perishable;
  final bool consumable;
  final bool sensitive;
  final String? photoFileId;
  final String? note;
  final bool isActive;
  final double stock;
  final int lotsCount;
  final List<String> locations;
  final bool low;

  StockItem({
    required this.id,
    required this.name,
    required this.categoryId,
    this.categoryName,
    this.categoryIcon,
    this.requiresFridge = false,
    this.unitId,
    required this.unit,
    this.dosesPerUnit,
    this.minThreshold = 0,
    this.perishable = true,
    this.consumable = true,
    this.sensitive = false,
    this.photoFileId,
    this.note,
    this.isActive = true,
    this.stock = 0,
    this.lotsCount = 0,
    this.locations = const [],
    this.low = false,
  });

  factory StockItem.fromMap(Map<String, dynamic> m) => StockItem(
    id: m['_id'] as String,
    name: m['name'] as String? ?? '?',
    categoryId: m['categoryId'] as String? ?? '',
    categoryName: m['categoryName'] as String?,
    categoryIcon: m['categoryIcon'] as String?,
    requiresFridge: m['requiresFridge'] == true,
    unitId: m['unitId'] as String?,
    unit: m['unit'] as String? ?? '',
    dosesPerUnit: (m['dosesPerUnit'] as num?)?.toInt(),
    minThreshold: _d(m['minThreshold']),
    perishable: m['perishable'] != false,
    consumable: m['consumable'] != false,
    sensitive: m['sensitive'] == true,
    photoFileId: m['photoFileId'] as String?,
    note: m['note'] as String?,
    isActive: m['isActive'] != false,
    stock: _d(m['stock']),
    lotsCount: (m['lotsCount'] as num?)?.toInt() ?? 0,
    locations: (m['locations'] as List? ?? const []).map((e) => e.toString()).toList(),
    low: m['low'] == true,
  );
}

/// Accueil du module : catégories et chiffres clés.
class StockMeta {
  final List<StockCategory> categories;
  final int items;
  final int magasins;
  final int frigos;
  final int lots;

  StockMeta({
    required this.categories,
    required this.items,
    required this.magasins,
    required this.frigos,
    required this.lots,
  });

  factory StockMeta.fromMap(Map<String, dynamic> m) {
    final c = Map<String, dynamic>.from(m['counts'] as Map? ?? const {});
    int n(String k) => (c[k] as num?)?.toInt() ?? 0;
    return StockMeta(
      categories: (m['categories'] as List? ?? const [])
          .map((x) => StockCategory.fromMap(Map<String, dynamic>.from(x)))
          .toList(),
      items: n('items'),
      magasins: n('magasins'),
      frigos: n('frigos'),
      lots: n('lots'),
    );
  }
}

/// Affiche une quantité sans « ,0 » inutile.
String stockQty(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(2).replaceAll('.', ',');

// --- Chaîne du froid (M6) ------------------------------------------------------------------

/// Date du serveur (UTC, sans fuseau) → heure locale du téléphone.
DateTime? stockDate(dynamic v) {
  if (v is! String || v.isEmpty) return null;
  return DateTime.tryParse(v.endsWith('Z') || v.contains('+') ? v : '${v}Z')?.toLocal();
}

/// Une version d'un relevé : la saisie d'origine ou une correction.
class FridgeReadingVersion {
  final double temperature;
  final double? humidity;
  final String status;
  final String by;
  final DateTime? at;

  FridgeReadingVersion({required this.temperature, this.humidity, required this.status, this.by = '', this.at});

  factory FridgeReadingVersion.fromMap(Map<String, dynamic> m) => FridgeReadingVersion(
    temperature: _d(m['temperature']),
    humidity: _dn(m['humidity']),
    status: m['status'] as String? ?? 'ok',
    by: m['by'] as String? ?? '',
    at: stockDate(m['at']),
  );
}

/// Relevé du jour d'un frigo (température, humidité), fiche « Frigos pour vaccins ».
/// Corrigeable plusieurs fois : [history] garde chaque version remplacée (qui, quand).
class FridgeReading {
  final String id;
  final String locationId;
  final String date; // AAAA-MM-JJ
  final String hour; // « 22:00 »
  final double temperature;
  final double? humidity;
  final String status; // ok | too_cold | too_hot
  final double tempMin;
  final double tempMax;
  final String? note;
  final String by; // auteur de la dernière saisie / correction
  final DateTime? at; // heure de la dernière saisie / correction
  final List<FridgeReadingVersion> history; // versions remplacées, de la plus ancienne à la plus récente

  FridgeReading({
    required this.id,
    required this.locationId,
    required this.date,
    required this.hour,
    required this.temperature,
    this.humidity,
    required this.status,
    required this.tempMin,
    required this.tempMax,
    this.note,
    this.by = '',
    this.at,
    this.history = const [],
  });

  bool get ok => status == 'ok';
  int get corrections => history.length;

  /// Toutes les versions, de la plus récente (l'actuelle) à la saisie d'origine.
  List<FridgeReadingVersion> get versions => [
    FridgeReadingVersion(temperature: temperature, humidity: humidity, status: status, by: by, at: at),
    ...history.reversed,
  ];

  factory FridgeReading.fromMap(Map<String, dynamic> m) => FridgeReading(
    id: m['_id'] as String,
    locationId: m['locationId'] as String? ?? '',
    date: m['date'] as String? ?? '',
    hour: m['hour'] as String? ?? '22:00',
    temperature: _d(m['temperature']),
    humidity: _dn(m['humidity']),
    status: m['status'] as String? ?? 'ok',
    tempMin: _d(m['tempMin']),
    tempMax: _d(m['tempMax']),
    note: m['note'] as String?,
    by: m['by'] as String? ?? '',
    at: stockDate(m['at']),
    history: (m['previous'] as List? ?? const [])
        .map((e) => FridgeReadingVersion.fromMap(Map<String, dynamic>.from(e)))
        .toList(),
  );
}

/// Frigo tel qu'affiché sur l'écran « Frigos pour vaccins ».
class Fridge {
  final StockLocation location;
  final int lotsCount;
  final int toCheckCount;
  final FridgeReading? last;
  final FridgeReading? day; // relevé du jour affiché (peut être null)

  Fridge({required this.location, this.lotsCount = 0, this.toCheckCount = 0, this.last, this.day});

  String get id => location.id;
  String get name => location.name;
  double get tempMin => location.tempMin ?? 2;
  double get tempMax => location.tempMax ?? 8;
  String get hour => location.readingHour ?? '22:00';

  factory Fridge.fromMap(Map<String, dynamic> m) {
    FridgeReading? r(String k) => m[k] == null ? null : FridgeReading.fromMap(Map<String, dynamic>.from(m[k]));
    return Fridge(
      location: StockLocation.fromMap(m),
      lotsCount: (m['lotsCount'] as num?)?.toInt() ?? 0,
      toCheckCount: (m['toCheckCount'] as num?)?.toInt() ?? 0,
      last: r('lastReading'),
      day: r('dayReading'),
    );
  }
}

/// « 22:00 » → « 22h », « 21:30 » → « 21h30 ».
String fridgeHour(String h) {
  final p = h.split(':');
  return p.length == 2 && p[1] == '00' ? '${int.tryParse(p[0]) ?? p[0]}h' : h.replaceFirst(':', 'h');
}

/// Nombre au format de la fiche du client : point décimal, une décimale (6.3).
String fridgeNum(double v) => v.toStringAsFixed(1);

/// Message WhatsApp en texte classique, exactement au format de la fiche du client.
String fridgeWhatsAppText(List<Fridge> fridges) {
  final withReading = fridges.where((f) => f.day != null).toList();
  final hours = withReading.map((f) => f.day!.hour).toSet();
  final b = StringBuffer('.#FRIGOS POUR VACCINS\n');
  if (hours.length <= 1) b.write('Horaire relevé: ${fridgeHour(hours.isEmpty ? '22:00' : hours.first)}\n');
  for (final f in withReading) {
    final r = f.day!;
    b.write('\n* ${f.name}\n');
    if (hours.length > 1) b.write('Horaire relevé: ${fridgeHour(r.hour)}\n');
    b.write('Temp: ${fridgeNum(r.temperature)}°C\n');
    if (r.humidity != null) b.write('Humidité: ${fridgeNum(r.humidity!)}%\n');
  }
  return b.toString().trimRight();
}

// --- Contenu d'un lieu (frigo ou magasin) --------------------------------------------------

class StockContentLot {
  final String lotId;
  final String lotNumber;
  final double quantity;
  final String? expiryDate; // AAAA-MM-JJ
  final bool toCheck;
  final String? toCheckReason;

  StockContentLot({
    required this.lotId,
    required this.lotNumber,
    required this.quantity,
    this.expiryDate,
    this.toCheck = false,
    this.toCheckReason,
  });

  DateTime? get expiry => expiryDate == null ? null : DateTime.tryParse(expiryDate!);

  factory StockContentLot.fromMap(Map<String, dynamic> m) => StockContentLot(
    lotId: m['lotId'] as String,
    lotNumber: m['lotNumber'] as String? ?? '?',
    quantity: _d(m['quantity']),
    expiryDate: m['expiryDate'] as String?,
    toCheck: m['toCheck'] == true,
    toCheckReason: m['toCheckReason'] as String?,
  );
}

/// Un article rangé dans un lieu, avec ses lots (celui qui périme le plus tôt en premier).
class StockContentItem {
  final String itemId;
  final String itemName;
  final String unit;
  final int? dosesPerUnit;
  final String? photoFileId;
  final String categoryIcon;
  final bool requiresFridge;
  final double total;
  final int toCheck;
  final List<StockContentLot> lots;

  StockContentItem({
    required this.itemId,
    required this.itemName,
    required this.unit,
    this.dosesPerUnit,
    this.photoFileId,
    this.categoryIcon = '📦',
    this.requiresFridge = false,
    required this.total,
    this.toCheck = 0,
    this.lots = const [],
  });

  factory StockContentItem.fromMap(Map<String, dynamic> m) => StockContentItem(
    itemId: m['itemId'] as String,
    itemName: m['itemName'] as String? ?? '?',
    unit: m['unit'] as String? ?? '',
    dosesPerUnit: (m['dosesPerUnit'] as num?)?.toInt(),
    photoFileId: m['photoFileId'] as String?,
    categoryIcon: m['categoryIcon'] as String? ?? '📦',
    requiresFridge: m['requiresFridge'] == true,
    total: _d(m['total']),
    toCheck: (m['toCheck'] as num?)?.toInt() ?? 0,
    lots: (m['lots'] as List? ?? const []).map((e) => StockContentLot.fromMap(Map<String, dynamic>.from(e))).toList(),
  );
}

// --- Réceptions (M2) -------------------------------------------------------------------------

/// Une ligne de réception = un lot reçu.
class ReceptionLine {
  final String itemId;
  final String itemName;
  final String unit;
  final String? photoFileId;
  final String categoryIcon;
  final bool perishable;
  final String? lotNumber; // « SANS-LOT » pour le matériel reçu sans n°
  final String? expiryDate; // AAAA-MM-JJ
  final String locationId;
  final String locationName;
  final String? locationType;
  final double quantity; // quantité comptée (entre en stock)
  final double? quantityDelivered; // quantité du bon de livraison
  final double? unitCost; // coût d'achat par unité en FCFA (saisi à la validation)
  final double? totalCost; // quantité × coût unitaire, en FCFA

  ReceptionLine({
    required this.itemId,
    required this.itemName,
    this.unit = '',
    this.photoFileId,
    this.categoryIcon = '📦',
    this.perishable = true,
    this.lotNumber,
    this.expiryDate,
    required this.locationId,
    required this.locationName,
    this.locationType,
    required this.quantity,
    this.quantityDelivered,
    this.unitCost,
    this.totalCost,
  });

  bool get hasGap => quantityDelivered != null && quantityDelivered != quantity;
  bool get noLot => lotNumber == null || lotNumber == 'SANS-LOT';

  factory ReceptionLine.fromMap(Map<String, dynamic> m) => ReceptionLine(
    itemId: m['itemId'] as String,
    itemName: m['itemName'] as String? ?? '?',
    unit: m['unit'] as String? ?? '',
    photoFileId: m['photoFileId'] as String?,
    categoryIcon: m['categoryIcon'] as String? ?? '📦',
    perishable: m['perishable'] != false,
    lotNumber: m['lotNumber'] as String?,
    expiryDate: m['expiryDate'] as String?,
    locationId: m['locationId'] as String,
    locationName: m['locationName'] as String? ?? '?',
    locationType: m['locationType'] as String?,
    quantity: _d(m['quantity']),
    quantityDelivered: _dn(m['quantityDelivered']),
    unitCost: _dn(m['unitCost']),
    totalCost: _dn(m['totalCost']),
  );

  Map<String, dynamic> toBody() => {
    'itemId': itemId,
    'lotNumber': noLot ? null : lotNumber,
    'expiryDate': expiryDate,
    'locationId': locationId,
    'quantity': quantity,
    'quantityDelivered': quantityDelivered,
  };
}

class ReceptionEvent {
  final String action; // created | edited | refused | resent | validated
  final String by;
  final DateTime? at;
  final String? note;

  ReceptionEvent({required this.action, this.by = '', this.at, this.note});

  factory ReceptionEvent.fromMap(Map<String, dynamic> m) => ReceptionEvent(
    action: m['action'] as String? ?? '',
    by: m['by'] as String? ?? '',
    at: stockDate(m['at']),
    note: m['note'] as String?,
  );
}

/// Réception d'une livraison : à valider (pending), refusée (refused) ou validée (validated).
class StockReception {
  final String id;
  final String number;
  final String? supplierId;
  final String? supplier; // nom du fournisseur (tenu à jour s'il est renommé)
  final String? deliveryNote;
  final String? note;
  final String status;
  final List<ReceptionLine> lines;
  final String createdBy;
  final DateTime? createdAt;
  final String? validatedBy;
  final DateTime? validatedAt;
  final String? comment;
  final String? refusedBy;
  final DateTime? refusedAt;
  final String? refuseReason;
  final List<ReceptionEvent> history;
  final double unitsCount;
  final int gapsCount;
  final List<String> locations;
  final double? totalCost; // coût total en FCFA (réception validée)

  StockReception({
    required this.id,
    required this.number,
    this.supplierId,
    this.supplier,
    this.deliveryNote,
    this.note,
    required this.status,
    this.lines = const [],
    this.createdBy = '',
    this.createdAt,
    this.validatedBy,
    this.validatedAt,
    this.comment,
    this.refusedBy,
    this.refusedAt,
    this.refuseReason,
    this.history = const [],
    this.unitsCount = 0,
    this.gapsCount = 0,
    this.locations = const [],
    this.totalCost,
  });

  bool get pending => status == 'pending';
  bool get refused => status == 'refused';
  bool get validated => status == 'validated';

  /// « BL-2611-045 · VétoPharma » (ou le n° interne s'il n'y a pas de bon).
  String get title => deliveryNote == null ? number : '$number · BL $deliveryNote';

  factory StockReception.fromMap(Map<String, dynamic> m) => StockReception(
    id: m['_id'] as String,
    number: m['number'] as String? ?? '?',
    supplierId: m['supplierId'] as String?,
    supplier: m['supplier'] as String?,
    deliveryNote: m['deliveryNote'] as String?,
    note: m['note'] as String?,
    status: m['status'] as String? ?? 'pending',
    lines: (m['lines'] as List? ?? const []).map((e) => ReceptionLine.fromMap(Map<String, dynamic>.from(e))).toList(),
    createdBy: m['createdBy'] as String? ?? '',
    createdAt: stockDate(m['createdAt']),
    validatedBy: m['validatedBy'] as String?,
    validatedAt: stockDate(m['validatedAt']),
    comment: m['comment'] as String?,
    refusedBy: m['refusedBy'] as String?,
    refusedAt: stockDate(m['refusedAt']),
    refuseReason: m['refuseReason'] as String?,
    history: (m['history'] as List? ?? const [])
        .map((e) => ReceptionEvent.fromMap(Map<String, dynamic>.from(e)))
        .toList(),
    unitsCount: _d(m['unitsCount']),
    gapsCount: (m['gapsCount'] as num?)?.toInt() ?? 0,
    locations: (m['locations'] as List? ?? const []).map((e) => e.toString()).toList(),
    totalCost: _dn(m['totalCost']),
  );
}

/// Montant en FCFA, avec des espaces pour les milliers : « 125 000 FCFA ».
String stockFcfa(double v) {
  final whole = v.round().abs().toString();
  final b = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) b.write(' ');
    b.write(whole[i]);
  }
  return '${v < 0 ? '-' : ''}$b FCFA';
}

/// Une entrée en stock (historique des entrées, maquette écran 07).
class StockEntry {
  final String id;
  final String itemName;
  final String unit;
  final String? photoFileId;
  final String? lotNumber;
  final String? expiryDate;
  final double quantity;
  final String? locationName;
  final String? locationType;
  final String? receptionId;
  final String? receptionNumber;
  final String? supplier;
  final String? receivedBy;
  final String? validatedBy;
  final DateTime? at;

  StockEntry({
    required this.id,
    required this.itemName,
    this.unit = '',
    this.photoFileId,
    this.lotNumber,
    this.expiryDate,
    required this.quantity,
    this.locationName,
    this.locationType,
    this.receptionId,
    this.receptionNumber,
    this.supplier,
    this.receivedBy,
    this.validatedBy,
    this.at,
  });

  factory StockEntry.fromMap(Map<String, dynamic> m) => StockEntry(
    id: m['_id'] as String,
    itemName: m['itemName'] as String? ?? '?',
    unit: m['unit'] as String? ?? '',
    photoFileId: m['photoFileId'] as String?,
    lotNumber: m['lotNumber'] as String?,
    expiryDate: m['expiryDate'] as String?,
    quantity: _d(m['quantity']),
    locationName: m['locationName'] as String?,
    locationType: m['locationType'] as String?,
    receptionId: m['receptionId'] as String?,
    receptionNumber: m['receptionNumber'] as String?,
    supplier: m['supplier'] as String?,
    receivedBy: m['receivedBy'] as String?,
    validatedBy: m['validatedBy'] as String?,
    at: stockDate(m['at']),
  );
}

// --- Catalogue, fiche de stock, déplacements (M3) --------------------------------------------

/// Un lot d'un article dans un lieu (fiche de stock).
class StockLotPlace {
  final String lotId;
  final String lotNumber;
  final double quantity;
  final String? expiryDate;
  final bool toCheck;
  final String? toCheckReason;
  final String locationId;
  final String locationName;
  final String? locationType;

  StockLotPlace({
    required this.lotId,
    required this.lotNumber,
    required this.quantity,
    this.expiryDate,
    this.toCheck = false,
    this.toCheckReason,
    required this.locationId,
    required this.locationName,
    this.locationType,
  });

  bool get inFridge => locationType == 'frigo';

  factory StockLotPlace.fromMap(Map<String, dynamic> m) => StockLotPlace(
    lotId: m['lotId'] as String,
    lotNumber: m['lotNumber'] as String? ?? '?',
    quantity: _d(m['quantity']),
    expiryDate: m['expiryDate'] as String?,
    toCheck: m['toCheck'] == true,
    toCheckReason: m['toCheckReason'] as String?,
    locationId: m['locationId'] as String? ?? '',
    locationName: m['locationName'] as String? ?? '?',
    locationType: m['locationType'] as String?,
  );
}

/// Un mouvement de la fiche de stock, avec le solde (stock total) après lui.
class StockMovement {
  final String id;
  final String type; // entree | sortie | deplacement | correction
  final double quantity;
  final double delta;
  final double balance;
  final String? lotNumber;
  final String? fromLocationName;
  final String? toLocationName;
  final String? farmName;
  final String? note;
  final String by;
  final DateTime? at;

  StockMovement({
    required this.id,
    required this.type,
    required this.quantity,
    required this.delta,
    required this.balance,
    this.lotNumber,
    this.fromLocationName,
    this.toLocationName,
    this.farmName,
    this.note,
    this.by = '',
    this.at,
  });

  factory StockMovement.fromMap(Map<String, dynamic> m) => StockMovement(
    id: m['_id'] as String,
    type: m['type'] as String? ?? '',
    quantity: _d(m['quantity']),
    delta: _d(m['delta']),
    balance: _d(m['balance']),
    lotNumber: m['lotNumber'] as String?,
    fromLocationName: m['fromLocationName'] as String?,
    toLocationName: m['toLocationName'] as String?,
    farmName: m['farmName'] as String?,
    note: m['note'] as String?,
    by: m['by'] as String? ?? '',
    at: stockDate(m['at']),
  );
}

// --- Livraisons aux bâtiments (M4) -----------------------------------------------------------

/// Un retour (ré-entrée en stock) sur une livraison.
class StockDeliveryReturn {
  final double quantity;
  final String reason;
  final String by;
  final DateTime? at;

  StockDeliveryReturn({required this.quantity, required this.reason, this.by = '', this.at});

  factory StockDeliveryReturn.fromMap(Map<String, dynamic> m) => StockDeliveryReturn(
    quantity: _d(m['quantity']),
    reason: m['reason'] as String? ?? '',
    by: m['by'] as String? ?? '',
    at: stockDate(m['at']),
  );
}

/// État à l'arrivée (clé serveur → libellé).
const stockArrivalStates = {
  'bon': 'Bon',
  'abime': 'Abîmé',
  'rupture_froid': 'Rupture de la chaîne du froid',
  'autre': 'Autre',
};

/// Livraison d'un lot à un bâtiment : « en route » puis « reçue » par le bâtiment.
class StockDelivery {
  final String id;
  final String number;
  final String farmId;
  final String farmName;
  final String itemId;
  final String itemName;
  final String unit;
  final String categoryIcon;
  final String? photoFileId;
  final String? lotId; // à expédier : lot proposé (ou aucun)
  final String lotNumber; // '' tant que l'expéditeur n'a pas choisi le lot
  final String? expiryDate;
  final String fromLocationName;
  final String? fromLocationType;
  final double quantity;
  final double requestedQuantity; // à expédier : la quantité accordée
  final double? askedQuantity; // demandée au départ, si la validation l'a réduite
  final String? driverName;
  final String? note;

  /// to_prevalidate (demande à prévalider) | pending (prévalidée, à expédier) | in_transit |
  /// received | cancelled (annulée avant expédition) | refused (refusée à la prévalidation)
  final String status;
  final String? needNumber; // liste des besoins d'où vient la demande
  final String? prevalidatedBy;
  final DateTime? prevalidatedAt;
  final String? prevalidationSource; // request (prévalidée) | needs (liste des besoins validée)
  final String? shippedBy;
  final DateTime? shippedAt;
  final String? cancelReason;
  final String? cancelledBy;
  final DateTime? cancelledAt;
  final String createdBy;
  final DateTime? createdAt;
  final double? receivedQuantity;
  final String? receivedState;
  final String? receivedNote;
  final String? receivedBy;
  final DateTime? receivedAt;
  final double gap;
  final double returnedQuantity;
  final List<StockDeliveryReturn> returns;
  final double? available; // à prévalider : disponible en stock pour cet article
  final StockAvailability? stockDetail; // à prévalider : stock, réservé, à vérifier, disponible

  StockDelivery({
    required this.id,
    required this.number,
    required this.farmId,
    required this.farmName,
    required this.itemId,
    required this.itemName,
    required this.unit,
    this.categoryIcon = '📦',
    this.photoFileId,
    this.lotId,
    required this.lotNumber,
    this.expiryDate,
    required this.fromLocationName,
    this.fromLocationType,
    required this.quantity,
    double? requestedQuantity,
    this.driverName,
    this.note,
    required this.status,
    this.needNumber,
    this.prevalidatedBy,
    this.prevalidatedAt,
    this.prevalidationSource,
    this.shippedBy,
    this.shippedAt,
    this.cancelReason,
    this.cancelledBy,
    this.cancelledAt,
    this.createdBy = '',
    this.createdAt,
    this.receivedQuantity,
    this.receivedState,
    this.receivedNote,
    this.receivedBy,
    this.receivedAt,
    this.gap = 0,
    this.returnedQuantity = 0,
    this.returns = const [],
    this.available,
    this.stockDetail,
    this.askedQuantity,
  }) : requestedQuantity = requestedQuantity ?? quantity;

  bool get inTransit => status == 'in_transit';

  /// Expédition créée sans liste des besoins (numéro EV-…), sinon liste des besoins (BS-…).
  bool get isDirect => needNumber?.startsWith('EV-') ?? false;
  bool get toPrevalidate => status == 'to_prevalidate';
  bool get pending => status == 'pending';
  bool get refused => status == 'refused';
  bool get cancelled => status == 'cancelled' || status == 'refused';
  bool get shipped => status == 'in_transit' || status == 'received';
  bool get fromFridge => fromLocationType == 'frigo';

  /// Quantité réellement partie (envoyée moins les retours).
  double get sent => quantity - returnedQuantity;

  factory StockDelivery.fromMap(Map<String, dynamic> m) {
    final r = m['received'] == null ? null : Map<String, dynamic>.from(m['received']);
    return StockDelivery(
      id: m['_id'] as String,
      number: m['number'] as String? ?? '?',
      farmId: m['farmId'] as String? ?? '',
      farmName: m['farmName'] as String? ?? '?',
      itemId: m['itemId'] as String? ?? '',
      itemName: m['itemName'] as String? ?? '?',
      unit: m['unit'] as String? ?? '',
      categoryIcon: m['categoryIcon'] as String? ?? '📦',
      photoFileId: m['photoFileId'] as String?,
      lotId: m['lotId'] as String?,
      lotNumber: m['lotNumber'] as String? ?? '',
      expiryDate: m['expiryDate'] as String?,
      fromLocationName: m['fromLocationName'] as String? ?? '',
      fromLocationType: m['fromLocationType'] as String?,
      quantity: _d(m['quantity']),
      requestedQuantity: m['requestedQuantity'] == null ? null : _d(m['requestedQuantity']),
      askedQuantity: m['askedQuantity'] == null ? null : _d(m['askedQuantity']),
      driverName: m['driverName'] as String?,
      note: m['note'] as String?,
      status: m['status'] as String? ?? 'in_transit',
      needNumber: m['needNumber'] as String?,
      prevalidatedBy: m['prevalidatedBy'] as String?,
      prevalidatedAt: stockDate(m['prevalidatedAt']),
      prevalidationSource: m['prevalidationSource'] as String?,
      shippedBy: m['shippedBy'] as String?,
      shippedAt: stockDate(m['shippedAt']),
      cancelReason: m['cancelReason'] as String?,
      cancelledBy: m['cancelledBy'] as String?,
      cancelledAt: stockDate(m['cancelledAt']),
      createdBy: m['createdBy'] as String? ?? '',
      createdAt: stockDate(m['createdAt']),
      receivedQuantity: r == null ? null : _d(r['quantity']),
      receivedState: r?['state'] as String?,
      receivedNote: r?['note'] as String?,
      receivedBy: r?['by'] as String?,
      receivedAt: r == null ? null : stockDate(r['at']),
      gap: _d(m['gap']),
      returnedQuantity: _d(m['returnedQuantity']),
      returns: [
        for (final x in (m['returns'] as List? ?? [])) StockDeliveryReturn.fromMap(Map<String, dynamic>.from(x)),
      ],
      available: _dn(m['available']),
      stockDetail: m['stockDetail'] == null
          ? null
          : StockAvailability.fromMap(Map<String, dynamic>.from(m['stockDetail'] as Map)),
    );
  }
}

// --- Matériel sur site et transferts (M5) ------------------------------------------------------

/// Un bâtiment et le matériel (non consommable) qu'il a sur place.
class StockSite {
  final String farmId;
  final String farmName;
  final int itemsCount;
  final double units;

  StockSite({required this.farmId, required this.farmName, this.itemsCount = 0, this.units = 0});

  factory StockSite.fromMap(Map<String, dynamic> m) => StockSite(
    farmId: m['farmId'] as String,
    farmName: m['farmName'] as String? ?? '?',
    itemsCount: (m['itemsCount'] as num?)?.toInt() ?? 0,
    units: _d(m['units']),
  );
}

/// Matériel présent dans un bâtiment (par article et n° de lot).
class StockSiteItem {
  final String farmId;
  final String farmName;
  final String itemId;
  final String itemName;
  final String unit;
  final String? photoFileId;
  final String categoryIcon;
  final String lotNumber;
  final double quantity;

  StockSiteItem({
    required this.farmId,
    required this.farmName,
    required this.itemId,
    required this.itemName,
    required this.unit,
    this.photoFileId,
    this.categoryIcon = '📦',
    required this.lotNumber,
    required this.quantity,
    this.inUse = 0,
    this.consumable = true,
  });

  /// Non consommable (pulvérisateur, abreuvoir…) : il ne s'utilise pas, il part par un transfert
  /// ou un retour ; pas de bouton « Utiliser » (sauf pour solder un « en utilisation »).
  final bool consumable;

  /// On peut déclarer une utilisation sur ce matériel.
  bool get usable => consumable || inUse > 0;

  /// quantity = EN STOCK (non ouvert) ; inUse = EN UTILISATION (ouvert, ex. un savon entamé).
  final double inUse;

  double get total => quantity + inUse;

  bool get noLot => lotNumber == 'SANS-LOT';

  factory StockSiteItem.fromMap(Map<String, dynamic> m) => StockSiteItem(
    farmId: m['farmId'] as String? ?? '',
    farmName: m['farmName'] as String? ?? '?',
    itemId: m['itemId'] as String? ?? '',
    itemName: m['itemName'] as String? ?? '?',
    unit: m['unit'] as String? ?? '',
    photoFileId: m['photoFileId'] as String?,
    categoryIcon: m['categoryIcon'] as String? ?? '📦',
    lotNumber: m['lotNumber'] as String? ?? 'SANS-LOT',
    quantity: _d(m['quantity']),
    inUse: _d(m['inUse']),
    consumable: m['consumable'] != false,
  );
}

/// Une ligne du journal du matériel d'un bâtiment.
class StockSiteEntry {
  final String id;
  final String farmName;
  final String itemId;
  final String itemName;
  final String unit;
  final String lotNumber;
  final String type; // inventaire | livraison | retour_livraison | transfert_sortie | transfert_entree | retour_magasin
  final double delta;
  final double before;
  final double after;
  final String? ref;
  final String? note;
  final String by;
  final DateTime? at;
  final double opened; // « Mis en utilisation » : combien ont été ouverts
  final String? reason; // sortie : casse | perime | perdu | donne | autre

  StockSiteEntry({
    required this.id,
    this.farmName = '',
    this.itemId = '',
    this.opened = 0,
    this.reason,
    required this.itemName,
    required this.unit,
    required this.lotNumber,
    required this.type,
    required this.delta,
    required this.before,
    required this.after,
    this.ref,
    this.note,
    this.by = '',
    this.at,
  });

  String get label => switch (type) {
    'inventaire' => 'Inventaire',
    'livraison' => 'Livraison reçue',
    'retour_livraison' => 'Retour d\'une livraison',
    'transfert_sortie' => 'Transfert vers un bâtiment',
    'transfert_entree' => 'Transfert reçu',
    'retour_magasin' => 'Retour au magasin',
    'utilisation' => 'Utilisé',
    'mise_en_utilisation' => 'Mis en utilisation',
    'termine' => 'Terminé',
    'sortie' => 'Sorti du stock',
    _ => type,
  };

  factory StockSiteEntry.fromMap(Map<String, dynamic> m) => StockSiteEntry(
    id: m['_id'] as String,
    farmName: m['farmName'] as String? ?? '',
    itemId: m['itemId'] as String? ?? '',
    // Premières lignes sans « opened » : la quantité est dans la remarque « N mis en utilisation ».
    opened: m['opened'] != null
        ? _d(m['opened'])
        : (m['type'] == 'mise_en_utilisation'
              ? (double.tryParse(((m['note'] as String?) ?? '').split(' ').first.replaceAll(',', '.')) ?? 0)
              : 0),
    reason: m['reason'] as String?,
    itemName: m['itemName'] as String? ?? '?',
    unit: m['unit'] as String? ?? '',
    lotNumber: m['lotNumber'] as String? ?? 'SANS-LOT',
    type: m['type'] as String? ?? '',
    delta: _d(m['delta']),
    before: _d(m['before']),
    after: _d(m['after']),
    ref: m['ref'] as String?,
    note: m['note'] as String?,
    by: m['by'] as String? ?? '',
    at: stockDate(m['at']),
  );
}

/// Historique « Déjà utilisé » : totaux par bâtiment × matériel, et le détail (paginé).
class StockUsageTotal {
  final String farmId;
  final String farmName;
  final String itemId;
  final String itemName;
  final String unit;
  final double used; // sorti du bâtiment (utilisé + terminé)
  final double opened; // mis en utilisation
  final int count; // nombre de lignes (sorties, utilisations)

  StockUsageTotal({
    required this.farmId,
    required this.farmName,
    required this.itemId,
    required this.itemName,
    required this.unit,
    required this.used,
    required this.opened,
    this.count = 0,
  });

  factory StockUsageTotal.fromMap(Map<String, dynamic> m) => StockUsageTotal(
    farmId: m['farmId'] as String? ?? '',
    farmName: m['farmName'] as String? ?? '?',
    itemId: m['itemId'] as String? ?? '',
    itemName: m['itemName'] as String? ?? '?',
    unit: m['unit'] as String? ?? '',
    used: _d(m['used']),
    opened: _d(m['opened']),
    count: (m['count'] as num?)?.toInt() ?? 0,
  );
}

class StockUsage {
  final int total;
  final List<StockSiteEntry> entries;
  final List<StockUsageTotal> totals;

  StockUsage({required this.total, required this.entries, required this.totals});
}

/// Historique des sorties du stock des bâtiments : lignes, total par matériel (used = sorti) et
/// nombre de sorties par raison (sur la période, toutes raisons).
class StockExits {
  final int total;
  final List<StockSiteEntry> entries;
  final List<StockUsageTotal> totals;
  final Map<String, int> reasons;

  StockExits({required this.total, required this.entries, required this.totals, required this.reasons});
}

/// Transfert de matériel : d'un bâtiment vers un autre (to_farm) ou retour au magasin (to_store).
class StockTransfer {
  final String id;
  final String number;
  final String kind;
  final String fromFarmId;
  final String fromFarmName;
  final String? toFarmName;
  final String? toLocationName;
  final String itemName;
  final String unit;
  final String categoryIcon;
  final String? photoFileId;
  final String lotNumber;
  final double quantity;
  final String? driverName;
  final String? reason;
  final String status; // pending (à expédier) | in_transit | received | rejected
  final String? groupId; // lignes créées ensemble : elles partent ou sont refusées ensemble
  final String? shippedBy;
  final DateTime? shippedAt;
  final String? rejectedBy;
  final DateTime? rejectedAt;
  final String? rejectedNote;
  final String createdBy;
  final DateTime? createdAt;
  final double? receivedQuantity;
  final String? receivedState;
  final String? receivedNote;
  final String? receivedBy;
  final DateTime? receivedAt;
  final double gap;

  StockTransfer({
    required this.id,
    required this.number,
    required this.kind,
    required this.fromFarmId,
    required this.fromFarmName,
    this.toFarmName,
    this.toLocationName,
    required this.itemName,
    required this.unit,
    this.categoryIcon = '📦',
    this.photoFileId,
    required this.lotNumber,
    required this.quantity,
    this.driverName,
    this.reason,
    required this.status,
    this.groupId,
    this.shippedBy,
    this.shippedAt,
    this.rejectedBy,
    this.rejectedAt,
    this.rejectedNote,
    this.createdBy = '',
    this.createdAt,
    this.receivedQuantity,
    this.receivedState,
    this.receivedNote,
    this.receivedBy,
    this.receivedAt,
    this.gap = 0,
  });

  bool get toStore => kind == 'to_store';
  bool get inTransit => status == 'in_transit';
  bool get isPending => status == 'pending' || status == 'shipping';
  bool get isRejected => status == 'rejected';
  String get destination => toStore ? (toLocationName ?? '?') : (toFarmName ?? '?');

  factory StockTransfer.fromMap(Map<String, dynamic> m) {
    final r = m['received'] == null ? null : Map<String, dynamic>.from(m['received']);
    final sh = m['shipped'] == null ? null : Map<String, dynamic>.from(m['shipped']);
    final rj = m['rejected'] == null ? null : Map<String, dynamic>.from(m['rejected']);
    return StockTransfer(
      id: m['_id'] as String,
      number: m['number'] as String? ?? '?',
      kind: m['kind'] as String? ?? 'to_farm',
      fromFarmId: m['fromFarmId'] as String? ?? '',
      fromFarmName: m['fromFarmName'] as String? ?? '?',
      toFarmName: m['toFarmName'] as String?,
      toLocationName: m['toLocationName'] as String?,
      itemName: m['itemName'] as String? ?? '?',
      unit: m['unit'] as String? ?? '',
      categoryIcon: m['categoryIcon'] as String? ?? '📦',
      photoFileId: m['photoFileId'] as String?,
      lotNumber: m['lotNumber'] as String? ?? 'SANS-LOT',
      quantity: _d(m['quantity']),
      driverName: m['driverName'] as String?,
      reason: m['reason'] as String?,
      status: m['status'] as String? ?? 'in_transit',
      groupId: m['groupId'] as String?,
      shippedBy: sh?['by'] as String?,
      shippedAt: sh == null ? null : stockDate(sh['at']),
      rejectedBy: rj?['by'] as String?,
      rejectedAt: rj == null ? null : stockDate(rj['at']),
      rejectedNote: rj?['note'] as String?,
      createdBy: m['createdBy'] as String? ?? '',
      createdAt: stockDate(m['createdAt']),
      receivedQuantity: r == null ? null : _d(r['quantity']),
      receivedState: r?['state'] as String?,
      receivedNote: r?['note'] as String?,
      receivedBy: r?['by'] as String?,
      receivedAt: r == null ? null : stockDate(r['at']),
      gap: _d(m['gap']),
    );
  }
}

// --- Liste des besoins (M7) ---------------------------------------------------------------------

/// Une ligne de la liste des besoins.
class StockNeedLine {
  final String id; // '' tant que la ligne n'est pas enregistrée
  final String itemId;
  final String itemName;
  final String unit;
  final String categoryIcon;
  final String? photoFileId;
  final String? locationId;
  final String? locationName;
  final String? locationType;
  final String? farmId; // bâtiment qui en a besoin : livraison à expédier après validation
  final String? farmName;
  final double quantity;
  final String? reason;
  final bool auto; // proposée automatiquement (article sensible sous son seuil)
  final double stockAtCreation;
  final double threshold;
  final String? decision; // granted | reduced | refused
  final double? grantedQuantity;
  final String? decisionNote;
  final String? deliveryId; // livraison « à expédier » créée à la validation
  final String? deliveryNumber;

  StockNeedLine({
    this.id = '',
    required this.itemId,
    required this.itemName,
    this.unit = '',
    this.categoryIcon = '📦',
    this.photoFileId,
    this.locationId,
    this.locationName,
    this.locationType,
    this.farmId,
    this.farmName,
    required this.quantity,
    this.reason,
    this.auto = false,
    this.stockAtCreation = 0,
    this.threshold = 0,
    this.decision,
    this.grantedQuantity,
    this.decisionNote,
    this.deliveryId,
    this.deliveryNumber,
  });

  bool get inFridge => locationType == 'frigo';

  Map<String, dynamic> toBody() => {
    if (id.isNotEmpty) 'id': id,
    'itemId': itemId,
    'locationId': locationId,
    'farmId': farmId,
    'quantity': quantity,
    'reason': reason,
    'auto': auto,
  };

  factory StockNeedLine.fromMap(Map<String, dynamic> m) => StockNeedLine(
    id: m['id'] as String? ?? '',
    itemId: m['itemId'] as String? ?? '',
    itemName: m['itemName'] as String? ?? '?',
    unit: m['unit'] as String? ?? '',
    categoryIcon: m['categoryIcon'] as String? ?? '📦',
    photoFileId: m['photoFileId'] as String?,
    locationId: m['locationId'] as String?,
    locationName: m['locationName'] as String?,
    locationType: m['locationType'] as String?,
    farmId: m['farmId'] as String?,
    farmName: m['farmName'] as String?,
    quantity: _d(m['quantity']),
    reason: m['reason'] as String?,
    auto: m['auto'] == true,
    stockAtCreation: _d(m['stockAtCreation']),
    threshold: _d(m['threshold']),
    decision: m['decision'] as String?,
    grantedQuantity: m['grantedQuantity'] == null ? null : _d(m['grantedQuantity']),
    decisionNote: m['decisionNote'] as String?,
    deliveryId: m['deliveryId'] as String?,
    deliveryNumber: m['deliveryNumber'] as String?,
  );
}

/// Stock d'un article, à jour : physique (tous les lots), dont « à vérifier », déjà réservé
/// (demandes prévalidées ou accordées encore à expédier) et disponible pour valider.
class StockAvailability {
  final double stock;
  final double toCheck;
  final double reserved;
  final double available;

  const StockAvailability({this.stock = 0, this.toCheck = 0, this.reserved = 0, this.available = 0});

  factory StockAvailability.fromMap(Map<String, dynamic> m) => StockAvailability(
    stock: _d(m['stock']),
    toCheck: _d(m['toCheck']),
    reserved: _d(m['reserved']),
    available: _d(m['available']),
  );

  double get free => available < 0 ? 0 : available;

  /// « En stock : 30 · réservé : 18 · à vérifier : 5 · disponible : 7 ».
  String detail(String unit) => [
    'En stock : ${stockQty(stock)}',
    if (reserved > 0) 'réservé : ${stockQty(reserved)}',
    if (toCheck > 0) 'à vérifier : ${stockQty(toCheck)}',
    'disponible : ${stockQty(free)} $unit',
  ].join(' · ');
}

/// Liste des besoins : brouillon (magasinier) → envoyée → validée (direction).
class StockNeed {
  final String id;
  final String number;
  final String status; // draft | sent | validated
  final List<StockNeedLine> lines;
  final String? note;
  final String createdBy;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final String? sentBy;
  final DateTime? sentAt;
  final String? validatedBy;
  final DateTime? validatedAt;
  final String? directionComment;
  // Résumé (liste) :
  final int linesCount;
  final int autoCount;
  final int grantedCount;
  final int refusedCount;
  final List<StockNeedLine> preview; // premiers produits (carte de la liste)
  final List<String> farms; // bâtiments concernés
  final Map<String, double> available; // envoyée : disponible par article (itemId)
  final Map<String, StockAvailability> stockDetail; // brouillon / envoyée : détail par article

  StockNeed({
    required this.id,
    required this.number,
    required this.status,
    this.lines = const [],
    this.note,
    this.createdBy = '',
    this.createdAt,
    this.updatedAt,
    this.sentBy,
    this.sentAt,
    this.validatedBy,
    this.validatedAt,
    this.directionComment,
    this.linesCount = 0,
    this.autoCount = 0,
    this.grantedCount = 0,
    this.refusedCount = 0,
    this.preview = const [],
    this.farms = const [],
    this.available = const {},
    this.stockDetail = const {},
  });

  bool get draft => status == 'draft';
  bool get sent => status == 'sent';
  bool get validated => status == 'validated';

  factory StockNeed.fromMap(Map<String, dynamic> m) {
    final lines = [for (final l in (m['lines'] as List? ?? [])) StockNeedLine.fromMap(Map<String, dynamic>.from(l))];
    return StockNeed(
      id: m['_id'] as String,
      number: m['number'] as String? ?? '?',
      status: m['status'] as String? ?? 'draft',
      lines: lines,
      note: m['note'] as String?,
      createdBy: m['createdBy'] as String? ?? '',
      createdAt: stockDate(m['createdAt']),
      updatedAt: stockDate(m['updatedAt']),
      sentBy: m['sentBy'] as String?,
      sentAt: stockDate(m['sentAt']),
      validatedBy: m['validatedBy'] as String?,
      validatedAt: stockDate(m['validatedAt']),
      directionComment: m['directionComment'] as String?,
      linesCount: (m['linesCount'] as num?)?.toInt() ?? lines.length,
      autoCount: (m['autoCount'] as num?)?.toInt() ?? lines.where((l) => l.auto).length,
      grantedCount:
          (m['grantedCount'] as num?)?.toInt() ??
          lines.where((l) => l.decision == 'granted' || l.decision == 'reduced').length,
      refusedCount: (m['refusedCount'] as num?)?.toInt() ?? lines.where((l) => l.decision == 'refused').length,
      preview: m['preview'] == null
          ? lines.take(4).toList()
          : [for (final l in m['preview'] as List) StockNeedLine.fromMap(Map<String, dynamic>.from(l))],
      farms: m['farms'] == null
          ? ({for (final l in lines) l.farmName}.whereType<String>().toList()..sort())
          : [for (final f in m['farms'] as List) f.toString()],
      available: {for (final e in Map<String, dynamic>.from(m['available'] as Map? ?? {}).entries) e.key: _d(e.value)},
      stockDetail: {
        for (final e in Map<String, dynamic>.from(m['stockDetail'] as Map? ?? {}).entries)
          e.key: StockAvailability.fromMap(Map<String, dynamic>.from(e.value as Map)),
      },
    );
  }
}

// --- Suivi et alertes (M8) -----------------------------------------------------------------------

/// Alerte calculée par le serveur ; [targetKind] dit quoi ouvrir : item | location | delivery | transfer.
class StockAlert {
  final String key;
  final String type; // low | expired | expiry | to_check | gap | late | unused
  final int severity; // 3 urgent, 2 important, 1 à surveiller
  final String title;
  final String detail;
  final DateTime? at;
  final String targetKind;
  final String targetId;

  StockAlert({
    required this.key,
    required this.type,
    required this.severity,
    required this.title,
    required this.detail,
    this.at,
    required this.targetKind,
    required this.targetId,
  });

  String get icon => switch (type) {
    'low' => '📉',
    'expired' => '⛔',
    'expiry' => '⏳',
    'to_check' => '🌡',
    'gap' => '⚠',
    'late' => '🚚',
    _ => '💤',
  };

  factory StockAlert.fromMap(Map<String, dynamic> m) {
    final t = Map<String, dynamic>.from(m['target'] ?? {});
    return StockAlert(
      key: m['key'] as String? ?? '',
      type: m['type'] as String? ?? '',
      severity: (m['severity'] as num?)?.toInt() ?? 1,
      title: m['title'] as String? ?? '',
      detail: m['detail'] as String? ?? '',
      at: stockDate(m['at']),
      targetKind: t['kind'] as String? ?? '',
      targetId: t['id'] as String? ?? '',
    );
  }
}

/// Un pas du parcours d'un lot.
class StockLotStep {
  final String type;
  final double quantity;
  final DateTime? at;
  final String? by;
  final String? note;
  final String? fromLocationName;
  final String? toLocationName;
  final String? farmName;

  StockLotStep({
    required this.type,
    required this.quantity,
    this.at,
    this.by,
    this.note,
    this.fromLocationName,
    this.toLocationName,
    this.farmName,
  });

  factory StockLotStep.fromMap(Map<String, dynamic> m) => StockLotStep(
    type: m['type'] as String? ?? '',
    quantity: _d(m['quantity']),
    at: stockDate(m['at']),
    by: m['by'] as String?,
    note: m['note'] as String?,
    fromLocationName: m['fromLocationName'] as String?,
    toLocationName: m['toLocationName'] as String?,
    farmName: m['farmName'] as String?,
  );
}

/// Utilisation d'un lot (article + n° de lot) : reçu, utilisé (livré − retours), restant.
class StockLotUsage {
  final String itemId;
  final String itemName;
  final String unit;
  final String? photoFileId;
  final String lotNumber;
  final String? expiryDate;
  final double received;
  final double used;
  final double remaining;
  final List<String> farms;
  final String state; // in_stock | empty | expired
  final List<(String, double)> perFarm;
  final List<StockLotStep> path;

  StockLotUsage({
    required this.itemId,
    required this.itemName,
    required this.unit,
    this.photoFileId,
    required this.lotNumber,
    this.expiryDate,
    this.received = 0,
    this.used = 0,
    this.remaining = 0,
    this.farms = const [],
    this.state = 'in_stock',
    this.perFarm = const [],
    this.path = const [],
  });

  factory StockLotUsage.fromMap(Map<String, dynamic> m) => StockLotUsage(
    itemId: m['itemId'] as String? ?? '',
    itemName: m['itemName'] as String? ?? '?',
    unit: m['unit'] as String? ?? '',
    photoFileId: m['photoFileId'] as String?,
    lotNumber: m['lotNumber'] as String? ?? '?',
    expiryDate: m['expiryDate'] as String?,
    received: _d(m['received']),
    used: _d(m['used']),
    remaining: _d(m['remaining']),
    farms: [for (final f in (m['farms'] as List? ?? [])) f.toString()],
    state: m['state'] as String? ?? 'in_stock',
    perFarm: [
      for (final f in (m['perFarm'] as List? ?? [])) ((f as Map)['farmName']?.toString() ?? '?', _d(f['quantity'])),
    ],
    path: [for (final p in (m['path'] as List? ?? [])) StockLotStep.fromMap(Map<String, dynamic>.from(p))],
  );
}

// --- Journal des actions ---------------------------------------------------------------------

/// Une action enregistrée dans le journal du module (qui, quoi, quand).
class StockJournalEntry {
  final String id;
  final String userName;
  final String action; // CREATE, UPDATE, DELETE
  final String collection;
  final String type; // catalogue, lots, receptions… (voir stockJournalTypes)
  final String details;
  final DateTime? at;

  const StockJournalEntry({
    required this.id,
    required this.userName,
    required this.action,
    required this.collection,
    required this.type,
    required this.details,
    this.at,
  });

  factory StockJournalEntry.fromMap(Map<String, dynamic> m) => StockJournalEntry(
    id: m['_id']?.toString() ?? '',
    userName: m['userName']?.toString() ?? '',
    action: m['action']?.toString() ?? '',
    collection: m['collection']?.toString() ?? '',
    type: m['type']?.toString() ?? '',
    details: m['details']?.toString() ?? '',
    at: stockDate(m['timestamp']),
  );
}

/// Catégories du journal (même clés que le serveur, GET /stock/journal?type=…).
const stockJournalTypes = {
  'catalogue': 'Catalogue',
  'lots': 'Lots & déplacements',
  'receptions': 'Réceptions',
  'livraisons': 'Livraisons',
  'materiel': 'Matériel',
  'frigos': 'Frigos',
  'besoins': 'Besoins',
  'parametrage': 'Paramétrage',
};

/// Tris proposés (clé serveur → libellé).
const stockJournalSorts = {
  'date_desc': 'Plus récentes d\'abord',
  'date_asc': 'Plus anciennes d\'abord',
  'user_asc': 'Utilisateur (A → Z)',
  'user_desc': 'Utilisateur (Z → A)',
  'action': 'Type d\'action',
  'type': 'Catégorie',
};

/// Une ligne d'inventaire d'un bâtiment : ce qui a été compté (en stock) pour un article.
class StockInventoryLine {
  final String itemId;
  final String itemName;
  final String unit;
  final String categoryIcon;
  final String? photoFileId;
  final double systemQuantity; // dans l'appli au moment de la demande
  final double countedQuantity;
  final double? currentQuantity; // dans l'appli maintenant (demande en attente)
  final double? before; // remplacé à la validation
  final double? variance; // compté − avant (validée)

  StockInventoryLine({
    required this.itemId,
    required this.itemName,
    required this.unit,
    this.categoryIcon = '📦',
    this.photoFileId,
    this.systemQuantity = 0,
    this.countedQuantity = 0,
    this.currentQuantity,
    this.before,
    this.variance,
  });

  factory StockInventoryLine.fromMap(Map<String, dynamic> m) => StockInventoryLine(
    itemId: m['itemId'] as String? ?? '',
    itemName: m['itemName'] as String? ?? '?',
    unit: m['unit'] as String? ?? '',
    categoryIcon: m['categoryIcon'] as String? ?? '📦',
    photoFileId: m['photoFileId'] as String?,
    systemQuantity: _d(m['systemQuantity']),
    countedQuantity: _d(m['countedQuantity']),
    currentQuantity: m['currentQuantity'] == null ? null : _d(m['currentQuantity']),
    before: m['before'] == null ? null : _d(m['before']),
    variance: m['variance'] == null ? null : _d(m['variance']),
  );

  /// Ce que le compté remplace : avant (validée), sinon la quantité actuelle, sinon à la demande.
  double get reference => before ?? currentQuantity ?? systemQuantity;
  double get gap => variance ?? (countedQuantity - reference);
}

/// Inventaire d'un bâtiment (INV-…) : demandé (stock.inventaire), puis validé ou refusé
/// (stock.inventaire.valider). Validé : les quantités comptées remplacent le stock du bâtiment.
class StockInventory {
  final String id;
  final String number;
  final String farmId;
  final String farmName;
  final String status; // pending | validated | rejected
  final bool direct; // inventaire de départ (appliqué tout de suite)
  final List<StockInventoryLine> lines;
  final String? note;
  final String? createdBy;
  final DateTime? createdAt;
  final String? validatedBy;
  final DateTime? validatedAt;
  final String? rejectReason;
  final String? rejectedBy;
  final DateTime? rejectedAt;

  StockInventory({
    required this.id,
    required this.number,
    required this.farmId,
    required this.farmName,
    required this.status,
    this.direct = false,
    this.lines = const [],
    this.note,
    this.createdBy,
    this.createdAt,
    this.validatedBy,
    this.validatedAt,
    this.rejectReason,
    this.rejectedBy,
    this.rejectedAt,
  });

  factory StockInventory.fromMap(Map<String, dynamic> m) => StockInventory(
    id: m['_id'] as String? ?? '',
    number: m['number'] as String? ?? '',
    farmId: m['farmId'] as String? ?? '',
    farmName: m['farmName'] as String? ?? '?',
    status: m['status'] as String? ?? 'pending',
    direct: m['direct'] == true,
    lines: [
      for (final l in (m['lines'] as List? ?? [])) StockInventoryLine.fromMap(Map<String, dynamic>.from(l as Map)),
    ],
    note: m['note'] as String?,
    createdBy: m['createdBy'] as String?,
    createdAt: stockDate(m['createdAt']),
    validatedBy: m['validatedBy'] as String?,
    validatedAt: stockDate(m['validatedAt']),
    rejectReason: m['rejectReason'] as String?,
    rejectedBy: m['rejectedBy'] as String?,
    rejectedAt: stockDate(m['rejectedAt']),
  );

  bool get pending => status == 'pending' || status == 'validating';
  bool get validated => status == 'validated';
  bool get rejected => status == 'rejected';
  int get gapsCount => lines.where((l) => l.gap.abs() > 1e-9).length;
}
