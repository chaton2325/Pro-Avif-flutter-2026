// Modèles du module « Stock matériel » (routes /stock/* du backend).

class StockCategory {
  final String id;
  final String key; // vaccins | medicaments | materiel | (autres plus tard)
  final String name;
  final String icon;
  final bool requiresFridge;
  final bool perishableDefault;
  final int itemsCount;

  StockCategory({
    required this.id,
    required this.key,
    required this.name,
    required this.icon,
    required this.requiresFridge,
    required this.perishableDefault,
    this.itemsCount = 0,
  });

  factory StockCategory.fromMap(Map<String, dynamic> m) => StockCategory(
    id: m['_id'] as String,
    key: m['key'] as String? ?? '',
    name: m['name'] as String? ?? '?',
    icon: m['icon'] as String? ?? '📦',
    requiresFridge: m['requiresFridge'] == true,
    perishableDefault: m['perishableDefault'] == true,
    itemsCount: (m['itemsCount'] as num?)?.toInt() ?? 0,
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
