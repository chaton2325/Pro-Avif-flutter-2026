import 'package:flutter/material.dart';
import '../../models/stock.dart';
import '../../services/stock_service.dart';
import '../../utils/stock_colors.dart';
import '../../widgets/blocking_loader.dart';
import '../../widgets/stock_widgets.dart';
import 'stock_item_form_screen.dart';
import 'stock_location_form_screen.dart';

/// Paramétrage du stock (permission stock.parametrer) : catégories, lieux de stockage
/// (magasins et frigos) et fiches articles. Rien ne se supprime : un élément se désactive,
/// et seulement s'il ne contient plus de stock (l'historique reste lisible).
class StockSettingsScreen extends StatefulWidget {
  final int initialTab;

  const StockSettingsScreen({super.key, this.initialTab = 0});

  @override
  State<StockSettingsScreen> createState() => _StockSettingsScreenState();
}

class _StockSettingsScreenState extends State<StockSettingsScreen> with SingleTickerProviderStateMixin {
  final _api = StockService.instance;
  late final TabController _tabs = TabController(length: 5, vsync: this, initialIndex: widget.initialTab);
  final _search = TextEditingController();

  List<StockCategory>? _categories;
  List<StockUnit> _units = [];
  List<StockDriver> _drivers = [];
  List<StockLocation> _locations = [];
  List<StockItem> _items = [];
  String? _error;
  bool _showInactive = false;
  String _locFilter = 'tous'; // tous | magasin | frigo
  String? _catFilter; // id de catégorie (onglet Articles)

  @override
  void initState() {
    super.initState();
    _tabs.addListener(() {
      if (!_tabs.indexIsChanging && mounted) setState(() {});
    });
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([
        _api.categories(includeInactive: true),
        _api.locations(includeInactive: true),
        _api.items(includeInactive: true),
        _api.units(includeInactive: true),
        _api.drivers(includeInactive: true),
      ]);
      if (!mounted) return;
      setState(() {
        _categories = r[0] as List<StockCategory>;
        _locations = r[1] as List<StockLocation>;
        _items = r[2] as List<StockItem>;
        _units = r[3] as List<StockUnit>;
        _drivers = r[4] as List<StockDriver>;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  List<StockCategory> get _activeCategories => (_categories ?? []).where((c) => c.isActive).toList();

  /// Active / désactive après confirmation, sous chargement bloquant.
  Future<void> _toggle({required String what, required bool active, required Future<void> Function() call}) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(active ? 'Réactiver $what ?' : 'Désactiver $what ?'),
        content: Text(
          active
              ? 'Il réapparaîtra dans les listes de saisie.'
              : "Il disparaît des listes de saisie. Son historique reste consultable et vous pourrez le réactiver.",
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: StockColors.teal),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(active ? 'Réactiver' : 'Désactiver'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await runBlocking(context, call);
      if (!mounted) return;
      stockSnack(context, active ? 'Réactivé' : 'Désactivé', ok: true);
      await _load();
    } catch (e) {
      if (mounted) stockSnack(context, e.toString());
    }
  }

  // --- Navigation vers les formulaires -----------------------------------------------------
  Future<void> _openCategory([StockCategory? c]) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: StockColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => _CategorySheet(category: c),
    );
    if (saved == true && mounted) {
      stockSnack(context, c == null ? 'Catégorie créée' : 'Catégorie modifiée', ok: true);
      _load();
    }
  }

  Future<void> _openUnit([StockUnit? u]) async {
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: StockColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => _UnitSheet(unit: u),
    );
    if (saved == true && mounted) {
      stockSnack(context, u == null ? 'Unité créée' : 'Unité renommée', ok: true);
      _load();
    }
  }

  Future<void> _openDriver([StockDriver? d]) async {
    final saved = await showStockDriverSheet(context, driver: d);
    if (saved != null && mounted) {
      stockSnack(context, d == null ? 'Chauffeur créé' : 'Chauffeur modifié', ok: true);
      _load();
    }
  }

  Future<void> _openLocation([StockLocation? l]) async {
    final saved = await Navigator.push<String>(
      context,
      MaterialPageRoute(
        builder: (_) => StockLocationFormScreen(
          location: l,
          magasins: _locations.where((x) => !x.isFridge && x.isActive && x.id != l?.id).toList(),
        ),
      ),
    );
    if (saved != null && mounted) {
      final what = saved == 'frigo' ? 'Frigo' : 'Magasin';
      stockSnack(context, l == null ? '$what créé' : '$what modifié', ok: true);
      _load();
    }
  }

  Future<void> _openItem([StockItem? i]) async {
    final saved = await Navigator.push<Object>(
      context,
      MaterialPageRoute(
        builder: (_) =>
            StockItemFormScreen(item: i, categories: _activeCategories, units: _units, initialCategoryId: _catFilter),
      ),
    );
    if (saved == 'deleted' && mounted) {
      _load(); // message déjà affiché par la suppression
    } else if (saved == true && mounted) {
      stockSnack(context, i == null ? 'Article créé' : 'Article modifié', ok: true);
      _load();
    }
  }

  // --- Écran -------------------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final fab = switch (_tabs.index) {
      0 => ('Nouvelle catégorie', () => _openCategory()),
      1 => ('Nouvelle unité', () => _openUnit()),
      2 => ('Nouveau lieu / frigo', () => _openLocation()),
      3 => ('Nouveau chauffeur', () => _openDriver()),
      _ => ('Nouvel article', () => _openItem()),
    };
    return Scaffold(
      backgroundColor: StockColors.surface,
      appBar: AppBar(
        backgroundColor: StockColors.tealDark,
        foregroundColor: Colors.white,
        title: const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Paramétrage', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
            Text('Stock matériel', style: TextStyle(fontSize: 12, color: Colors.white70)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: _showInactive ? 'Masquer les désactivés' : 'Afficher les désactivés',
            icon: Icon(_showInactive ? Icons.visibility_rounded : Icons.visibility_off_outlined),
            onPressed: () => setState(() => _showInactive = !_showInactive),
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          indicatorColor: Colors.white,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white60,
          labelStyle: const TextStyle(fontWeight: FontWeight.w700),
          tabs: const [
            Tab(text: 'Catégories'),
            Tab(text: 'Unités'),
            Tab(text: 'Lieux'),
            Tab(text: 'Chauffeurs'),
            Tab(text: 'Articles'),
          ],
        ),
      ),
      floatingActionButton: _categories == null
          ? null
          : FloatingActionButton.extended(
              backgroundColor: StockColors.teal,
              foregroundColor: Colors.white,
              onPressed: fab.$2,
              icon: const Icon(Icons.add_rounded),
              label: Text(fab.$1),
            ),
      body: _error != null
          ? _errorView()
          : _categories == null
          ? const Center(child: CircularProgressIndicator(color: StockColors.teal))
          : TabBarView(
              controller: _tabs,
              children: [_categoriesTab(), _unitsTab(), _locationsTab(), _driversTab(), _itemsTab()],
            ),
    );
  }

  Widget _errorView() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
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
    ),
  );

  Widget _list(List<Widget> children, {String empty = 'Rien pour le moment.', Widget? header}) => RefreshIndicator(
    color: StockColors.teal,
    onRefresh: _load,
    child: ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
      children: [
        ?header,
        if (children.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 48),
            child: Text(
              empty,
              textAlign: TextAlign.center,
              style: const TextStyle(color: StockColors.muted, height: 1.4),
            ),
          ),
        ...children,
      ],
    ),
  );

  Widget _card({
    required Widget leading,
    required String title,
    required String subtitle,
    List<Widget> tags = const [],
    required bool active,
    required VoidCallback onTap,
    required VoidCallback onToggle,
    double indent = 0,
  }) => Padding(
    padding: EdgeInsets.only(bottom: 8, left: indent),
    child: Opacity(
      opacity: active ? 1 : .55,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: StockColors.border),
            ),
            child: Row(
              children: [
                leading,
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15)),
                      const SizedBox(height: 2),
                      Text(subtitle, style: const TextStyle(fontSize: 12, color: StockColors.muted, height: 1.3)),
                      if (tags.isNotEmpty || !active) ...[
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 5,
                          runSpacing: 4,
                          children: [
                            ...tags,
                            if (!active)
                              const StockTag('DÉSACTIVÉ', background: Color(0xFFEDEDED), foreground: StockColors.muted),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
                PopupMenuButton<int>(
                  icon: const Icon(Icons.more_vert_rounded, color: StockColors.muted),
                  onSelected: (_) => onToggle(),
                  itemBuilder: (_) => [PopupMenuItem(value: 0, child: Text(active ? 'Désactiver' : 'Réactiver'))],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Widget _emoji(String e) => Container(
    width: 44,
    height: 44,
    decoration: BoxDecoration(color: StockColors.tealTint, borderRadius: BorderRadius.circular(12)),
    alignment: Alignment.center,
    child: Text(e, style: const TextStyle(fontSize: 21)),
  );

  // --- Onglet Catégories -------------------------------------------------------------------
  Widget _categoriesTab() {
    final cats = (_categories ?? []).where((c) => _showInactive || c.isActive).toList();
    return _list(
      [
        for (final c in cats)
          _card(
            leading: _emoji(c.icon),
            title: c.name,
            subtitle:
                '${c.itemsCount} article${c.itemsCount > 1 ? 's' : ''} · '
                '${c.requiresFridge ? 'frigo obligatoire' : 'magasin'}'
                '${c.perishableDefault ? '' : ' · non périssable par défaut'}',
            tags: [if (c.requiresFridge) const StockTag('❄ FRIGO')],
            active: c.isActive,
            onTap: () => _openCategory(c),
            onToggle: () => _toggle(
              what: 'la catégorie « ${c.name} »',
              active: !c.isActive,
              call: () => _api.setCategoryActive(c.id, !c.isActive),
            ),
          ),
      ],
      header: const Padding(
        padding: EdgeInsets.only(bottom: 10),
        child: Text(
          'Une catégorie « frigo obligatoire » ne se range que dans un frigo, et un frigo ne reçoit que ces '
          'catégories-là.',
          style: TextStyle(fontSize: 12.5, color: StockColors.muted, height: 1.35),
        ),
      ),
    );
  }

  // --- Onglet Unités -------------------------------------------------------------------------
  Widget _unitsTab() {
    final units = _units.where((u) => _showInactive || u.isActive).toList();
    return _list(
      [
        for (final u in units)
          _card(
            leading: _emoji('📏'),
            title: u.name,
            subtitle: '${u.itemsCount} article${u.itemsCount > 1 ? 's' : ''}',
            active: u.isActive,
            onTap: () => _openUnit(u),
            onToggle: () => _toggle(
              what: "l'unité « ${u.name} »",
              active: !u.isActive,
              call: () => _api.setUnitActive(u.id, !u.isActive),
            ),
          ),
      ],
      empty: 'Aucune unité.\nCréez la première (flacon, boîte, pièce…).',
      header: const Padding(
        padding: EdgeInsets.only(bottom: 10),
        child: Text(
          "L'unité fixe ce qui est compté en stock pour un article. Renommer une unité la renomme sur tous ses "
          "articles ; une unité désactivée n'est plus proposée pour les nouveaux articles.",
          style: TextStyle(fontSize: 12.5, color: StockColors.muted, height: 1.35),
        ),
      ),
    );
  }

  // --- Onglet Chauffeurs ---------------------------------------------------------------------
  Widget _driversTab() {
    final drivers = _drivers.where((d) => _showInactive || d.isActive).toList();
    return _list(
      [
        for (final d in drivers)
          _card(
            leading: _emoji('🚚'),
            title: d.name,
            subtitle: [
              if (d.phone != null) d.phone!,
              '${d.deliveriesCount} livraison${d.deliveriesCount > 1 ? 's' : ''}',
            ].join(' · '),
            active: d.isActive,
            onTap: () => _openDriver(d),
            onToggle: () => _toggle(
              what: 'le chauffeur « ${d.name} »',
              active: !d.isActive,
              call: () => _api.setDriverActive(d.id, !d.isActive),
            ),
          ),
      ],
      empty: 'Aucun chauffeur.\nAjoutez-les ici ou directement depuis une livraison.',
      header: const Padding(
        padding: EdgeInsets.only(bottom: 10),
        child: Text(
          "Le chauffeur est noté sur chaque livraison aux bâtiments. Renommer un chauffeur le renomme sur "
          "ses livraisons ; désactivé, il n'est plus proposé.",
          style: TextStyle(fontSize: 12.5, color: StockColors.muted, height: 1.35),
        ),
      ),
    );
  }

  // --- Onglet Lieux --------------------------------------------------------------------------
  Widget _locationCard(StockLocation l, {double indent = 0}) => _card(
    indent: indent,
    leading: _emoji(l.isFridge ? '❄️' : '🏬'),
    title: l.name,
    subtitle: [
      if (l.isFridge && l.parentName != null) 'dans ${l.parentName}',
      if (l.isFridge && l.tempMin != null)
        '${stockQty(l.tempMin!)} – ${stockQty(l.tempMax!)} °C · relevé ${l.readingHour ?? '22:00'}',
      '${l.lotsCount} lot${l.lotsCount > 1 ? 's' : ''} en stock',
      if (!l.isFridge && l.fridgesCount > 0) '${l.fridgesCount} frigo${l.fridgesCount > 1 ? 's' : ''}',
    ].join(' · '),
    tags: [
      if (l.isFridge) const StockTag('FRIGO'),
      if (l.lotsCount == 0) const StockTag('VIDE', background: Color(0xFFF0F2EF), foreground: StockColors.muted),
    ],
    active: l.isActive,
    onTap: () => _openLocation(l),
    onToggle: () =>
        _toggle(what: '« ${l.name} »', active: !l.isActive, call: () => _api.setLocationActive(l.id, !l.isActive)),
  );

  Widget _locationsTab() {
    final visible = _locations.where((l) => _showInactive || l.isActive).toList();
    final magasins = visible.where((l) => !l.isFridge).toList();
    final fridges = visible.where((l) => l.isFridge).toList();
    final children = <Widget>[];
    if (_locFilter == 'frigo') {
      children.addAll(fridges.map(_locationCard));
    } else if (_locFilter == 'magasin') {
      children.addAll(magasins.map(_locationCard));
    } else {
      // Chaque magasin suivi des frigos qu'il contient.
      for (final m in magasins) {
        children.add(_locationCard(m));
        children.addAll(fridges.where((f) => f.parentId == m.id).map((f) => _locationCard(f, indent: 22)));
      }
      final orphans = fridges.where((f) => !magasins.any((m) => m.id == f.parentId));
      children.addAll(orphans.map(_locationCard));
    }
    return _list(
      children,
      empty: "Aucun lieu de stockage.\nCommencez par créer un magasin, puis ses frigos.",
      header: Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Wrap(
          spacing: 8,
          children: [
            for (final f in const [('tous', 'Tous'), ('magasin', '🏬 Magasins'), ('frigo', '❄ Frigos')])
              ChoiceChip(
                label: Text(f.$2),
                selected: _locFilter == f.$1,
                selectedColor: StockColors.tealTint,
                onSelected: (_) => setState(() => _locFilter = f.$1),
              ),
          ],
        ),
      ),
    );
  }

  // --- Onglet Articles -----------------------------------------------------------------------
  Widget _itemsTab() {
    final q = _search.text.trim().toLowerCase();
    final items = _items
        .where((i) => _showInactive || i.isActive)
        .where((i) => _catFilter == null || i.categoryId == _catFilter)
        .where((i) => q.isEmpty || i.name.toLowerCase().contains(q))
        .toList();
    return _list(
      [
        for (final i in items)
          _card(
            leading: StockPhoto(fileId: i.photoFileId, fallback: i.categoryIcon ?? '📦', size: 48),
            title: i.name,
            subtitle: [
              i.categoryName ?? '?',
              i.dosesPerUnit != null ? '${i.unit} de ${i.dosesPerUnit} doses' : i.unit,
              'stock ${stockQty(i.stock)}',
              if (i.minThreshold > 0) 'seuil ${stockQty(i.minThreshold)}',
            ].join(' · '),
            tags: [
              if (!i.perishable) const StockTag('NON PÉRISSABLE'),
              if (!i.consumable) const StockTag('NON CONSOMMABLE'),
              if (i.sensitive)
                const StockTag('SENSIBLE', background: StockColors.warnTint, foreground: StockColors.warn),
              if (i.low && i.isActive)
                const StockTag('BAS', background: StockColors.warnTint, foreground: StockColors.warn),
              if (i.photoFileId == null)
                const StockTag('SANS PHOTO', background: Color(0xFFF0F2EF), foreground: StockColors.muted),
            ],
            active: i.isActive,
            onTap: () => _openItem(i),
            onToggle: () => _toggle(
              what: 'l\'article « ${i.name} »',
              active: !i.isActive,
              call: () => _api.setItemActive(i.id, !i.isActive),
            ),
          ),
      ],
      empty: _items.isEmpty ? 'Aucun article.\nCréez la première fiche article.' : 'Aucun article ne correspond.',
      header: Column(
        children: [
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: stockInput(
              'Rechercher un article',
            ).copyWith(prefixIcon: const Icon(Icons.search_rounded), isDense: true),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 40,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                ChoiceChip(
                  label: const Text('Toutes'),
                  selected: _catFilter == null,
                  selectedColor: StockColors.tealTint,
                  onSelected: (_) => setState(() => _catFilter = null),
                ),
                for (final c in _activeCategories) ...[
                  const SizedBox(width: 6),
                  ChoiceChip(
                    label: Text('${c.icon} ${c.name}'),
                    selected: _catFilter == c.id,
                    selectedColor: StockColors.tealTint,
                    onSelected: (_) => setState(() => _catFilter = c.id),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 8),
        ],
      ),
    );
  }
}

/// Création / modification d'une catégorie.
class _CategorySheet extends StatefulWidget {
  final StockCategory? category;

  const _CategorySheet({this.category});

  @override
  State<_CategorySheet> createState() => _CategorySheetState();
}

class _CategorySheetState extends State<_CategorySheet> {
  static const _icons = ['💉', '💊', '🪣', '🧴', '🧪', '🧤', '🌡️', '🧹', '📦'];
  late final _name = TextEditingController(text: widget.category?.name ?? '');
  late String _icon = widget.category?.icon ?? '📦';
  late bool _fridge = widget.category?.requiresFridge ?? false;
  late bool _perishable = widget.category?.perishableDefault ?? true;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'Le nom est obligatoire');
      return;
    }
    try {
      await runBlocking(
        context,
        () => StockService.instance.saveCategory(
          id: widget.category?.id,
          name: _name.text.trim(),
          icon: _icon,
          requiresFridge: _fridge,
          perishableDefault: _perishable,
        ),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(color: StockColors.border, borderRadius: BorderRadius.circular(9)),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              widget.category == null ? 'Nouvelle catégorie' : 'Modifier la catégorie',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.sentences,
              decoration: stockInput('Nom de la catégorie', hint: 'ex. Désinfectants'),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final e in _icons)
                  ChoiceChip(
                    label: Text(e, style: const TextStyle(fontSize: 18)),
                    selected: _icon == e,
                    selectedColor: StockColors.tealTint,
                    onSelected: (_) => setState(() => _icon = e),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            StockSwitch(
              title: 'Stockage en frigo obligatoire',
              subtitle: 'Ses articles ne se rangent que dans un frigo (ex. vaccins).',
              value: _fridge,
              onChanged: (v) => setState(() => _fridge = v),
            ),
            const SizedBox(height: 8),
            StockSwitch(
              title: 'Périssable par défaut',
              subtitle: 'Proposé à la création d\'un article de cette catégorie (modifiable par article).',
              value: _perishable,
              onChanged: (v) => setState(() => _perishable = v),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: Color(0xFF9B1C1C))),
            ],
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: StockColors.teal,
                padding: const EdgeInsets.symmetric(vertical: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              ),
              onPressed: _save,
              child: Text(widget.category == null ? 'Ajouter la catégorie' : 'Enregistrer'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Création / renommage d'une unité de suivi.
class _UnitSheet extends StatefulWidget {
  final StockUnit? unit;

  const _UnitSheet({this.unit});

  @override
  State<_UnitSheet> createState() => _UnitSheetState();
}

class _UnitSheetState extends State<_UnitSheet> {
  late final _name = TextEditingController(text: widget.unit?.name ?? '');
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'Le nom est obligatoire');
      return;
    }
    try {
      await runBlocking(context, () => StockService.instance.saveUnit(id: widget.unit?.id, name: _name.text.trim()));
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.unit == null ? 'Nouvelle unité de suivi' : "Renommer l'unité",
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
        ),
        if (widget.unit != null && widget.unit!.itemsCount > 0)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              "Le nouveau nom s'affichera sur ses ${widget.unit!.itemsCount} article(s).",
              style: const TextStyle(fontSize: 12.5, color: StockColors.muted),
            ),
          ),
        const SizedBox(height: 14),
        TextField(
          controller: _name,
          autofocus: true,
          decoration: stockInput("Nom de l'unité", hint: 'ex. bidon de 5 L'),
        ),
        if (_error != null) ...[
          const SizedBox(height: 10),
          Text(_error!, style: const TextStyle(color: Color(0xFF9B1C1C))),
        ],
        const SizedBox(height: 16),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: StockColors.teal,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          onPressed: _save,
          child: Text(widget.unit == null ? "Ajouter l'unité" : 'Enregistrer'),
        ),
      ],
    ),
  );
}

/// Création / modification d'un chauffeur (aussi utilisée depuis une livraison). Renvoie le
/// chauffeur enregistré, ou null si annulé.
Future<StockDriver?> showStockDriverSheet(BuildContext context, {StockDriver? driver}) =>
    showModalBottomSheet<StockDriver>(
      context: context,
      isScrollControlled: true,
      backgroundColor: StockColors.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => _DriverSheet(driver: driver),
    );

class _DriverSheet extends StatefulWidget {
  final StockDriver? driver;

  const _DriverSheet({this.driver});

  @override
  State<_DriverSheet> createState() => _DriverSheetState();
}

class _DriverSheetState extends State<_DriverSheet> {
  late final _name = TextEditingController(text: widget.driver?.name ?? '');
  late final _phone = TextEditingController(text: widget.driver?.phone ?? '');
  late final _note = TextEditingController(text: widget.driver?.note ?? '');
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _phone, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'Le nom est obligatoire');
      return;
    }
    String? clean(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();
    try {
      final saved = await runBlocking(
        context,
        () => StockService.instance.saveDriver(
          id: widget.driver?.id,
          name: _name.text.trim(),
          phone: clean(_phone),
          note: clean(_note),
        ),
      );
      if (mounted) Navigator.pop(context, saved);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
    child: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.driver == null ? 'Nouveau chauffeur' : 'Modifier le chauffeur',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _name,
            autofocus: widget.driver == null,
            textCapitalization: TextCapitalization.words,
            decoration: stockInput('Nom', hint: 'ex. Jean-Paul K.'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _phone,
            keyboardType: TextInputType.phone,
            decoration: stockInput('Téléphone (facultatif)'),
          ),
          const SizedBox(height: 12),
          TextField(controller: _note, maxLines: 2, decoration: stockInput('Remarque (facultatif)')),
          if (_error != null) ...[
            const SizedBox(height: 10),
            Text(_error!, style: const TextStyle(color: Color(0xFF9B1C1C))),
          ],
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: StockColors.teal,
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            onPressed: _save,
            child: Text(widget.driver == null ? 'Ajouter le chauffeur' : 'Enregistrer'),
          ),
        ],
      ),
    ),
  );
}
