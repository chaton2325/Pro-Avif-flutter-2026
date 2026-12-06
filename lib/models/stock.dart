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
