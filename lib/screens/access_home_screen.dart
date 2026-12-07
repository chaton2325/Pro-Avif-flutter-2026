import 'package:flutter/material.dart';
import '../models/access.dart';
import '../models/farm.dart';
import '../models/usine.dart';
import '../services/access_service.dart';
import '../services/mongo_service.dart';
import '../utils/access_colors.dart';
import '../widgets/access_widgets.dart';
import '../widgets/blocking_loader.dart';
import 'access_account_screen.dart';
import 'access_new_account_sheet.dart';
import 'access_role_screen.dart';

/// Module « Accès & permissions » : point central des droits de toutes les applications
/// (Pesées, Rapport journalier, Usine, Administration), ouvert depuis le choix de mode admin.
/// Onglets : Rôles (ce qu'un rôle permet), Comptes (qui a quel rôle, sur quel périmètre),
/// Fermes (créer une ferme et ses salles — les périmètres des affectations).
class AccessHomeScreen extends StatefulWidget {
  const AccessHomeScreen({super.key});

  @override
  State<AccessHomeScreen> createState() => _AccessHomeScreenState();
}

class _AccessHomeScreenState extends State<AccessHomeScreen> with SingleTickerProviderStateMixin {
  final _api = AccessService.instance;
  late final TabController _tabs = TabController(length: 3, vsync: this)..addListener(() => setState(() {}));

  bool _loading = true;
  String? _error;
  AccessCatalog? _catalog;
  List<AccessRole> _roles = [];
  List<AccessAccount> _accounts = [];
  List<Farm> _farms = [];
  List<Usine> _usines = [];

  String _roleQuery = '';
  String _accountQuery = '';
  String _accountFilter = 'all'; // all | user | usine_user

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = _catalog == null;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _api.catalog(),
        _api.roles(),
        _api.accounts(),
        MongoService().getFarms(),
        MongoService().getUsines(),
      ]);
      if (!mounted) return;
      setState(() {
        _catalog = results[0] as AccessCatalog;
        _roles = results[1] as List<AccessRole>;
        _accounts = results[2] as List<AccessAccount>;
        _farms = (results[3] as List<Farm>)..sort((a, b) => a.name.compareTo(b.name));
        _usines = (results[4] as List<Usine>)..sort((a, b) => a.name.compareTo(b.name));
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _openRole(AccessRole? role) async {
    final changed = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => AccessRoleScreen(
          catalog: _catalog!,
          role: role,
          allRoles: _roles,
          accounts: _accounts,
          farms: _farms,
          usines: _usines,
        ),
      ),
    );
    if (changed == true) _load();
  }

  Future<void> _newAccount() async {
    final created = await showAccessNewAccountSheet(
      context,
      catalog: _catalog!,
      roles: _roles,
      farms: _farms,
      usines: _usines,
    );
    if (created == null || !mounted) return;
    await _load();
    if (mounted) _openAccount(created);
  }

  Future<void> _openAccount(AccessAccount account) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            AccessAccountScreen(account: account, catalog: _catalog!, roles: _roles, farms: _farms, usines: _usines),
      ),
    );
    _load();
  }

  // ---------------------------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final overrides = _accounts.fold<int>(0, (t, a) => t + a.overridesCount);
    return Scaffold(
      backgroundColor: AccessColors.surface,
      body: Column(
        children: [
          Container(
            color: AccessColors.violet,
            child: SafeArea(
              bottom: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 16, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        IconButton(
                          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 20),
                          tooltip: 'Retour',
                          onPressed: () => Navigator.pop(context),
                        ),
                        const Flexible(
                          child: Text(
                            'Accès & permissions',
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800),
                          ),
                        ),
                        const SizedBox(width: 8),
                        const AccessBetaBadge(onDark: true),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Padding(
                      padding: const EdgeInsets.only(left: 12),
                      child: Row(
                        children: [
                          _stat('${_roles.length}', 'rôles'),
                          const SizedBox(width: 8),
                          _stat('${_accounts.length}', 'comptes'),
                          const SizedBox(width: 8),
                          _stat('${_farms.length}', 'fermes'),
                          const SizedBox(width: 8),
                          _stat('$overrides', 'exceptions'),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Material(
            color: Colors.white,
            child: TabBar(
              controller: _tabs,
              labelColor: AccessColors.violet,
              unselectedLabelColor: AccessColors.muted,
              indicatorColor: AccessColors.violet,
              indicatorWeight: 3,
              labelStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              tabs: const [
                Tab(text: 'Rôles'),
                Tab(text: 'Comptes'),
                Tab(text: 'Fermes'),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator(color: AccessColors.violet))
                : _error != null
                ? _errorView()
                : TabBarView(controller: _tabs, children: [_rolesTab(), _accountsTab(), _farmsTab()]),
          ),
        ],
      ),
      floatingActionButton: _loading || _error != null
          ? null
          : FloatingActionButton.extended(
              backgroundColor: AccessColors.violet,
              foregroundColor: Colors.white,
              icon: Icon(_tabs.index == 1 ? Icons.person_add_alt_1_rounded : Icons.add_rounded),
              label: Text(switch (_tabs.index) {
                0 => 'Nouveau rôle',
                1 => 'Nouveau compte',
                _ => 'Nouvelle ferme',
              }, style: const TextStyle(fontWeight: FontWeight.w700)),
              onPressed: () => switch (_tabs.index) {
                0 => _openRole(null),
                1 => _newAccount(),
                _ => _createFarm(),
              },
            ),
    );
  }

  Widget _stat(String value, String label) => Expanded(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.14), borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800),
          ),
          Text(label, style: const TextStyle(color: Colors.white, fontSize: 12)),
        ],
      ),
    ),
  );

  Widget _errorView() => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.cloud_off_rounded, size: 40, color: AccessColors.muted),
          const SizedBox(height: 12),
          Text(_error!, textAlign: TextAlign.center),
          const SizedBox(height: 12),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AccessColors.violet),
            onPressed: _load,
            child: const Text('Réessayer'),
          ),
        ],
      ),
    ),
  );

  Widget _search(String hint, ValueChanged<String> onChanged) => TextField(
    onChanged: onChanged,
    decoration: InputDecoration(
      hintText: hint,
      prefixIcon: const Icon(Icons.search_rounded, color: AccessColors.muted),
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFDCE2DD)),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFDCE2DD)),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: AccessColors.violet, width: 1.5),
      ),
    ),
  );

  // --- Rôles --------------------------------------------------------------------------------
  Widget _rolesTab() {
    final q = _roleQuery.toLowerCase();
    final roles = _roles.where((r) => r.name.toLowerCase().contains(q)).toList();
    return RefreshIndicator(
      color: AccessColors.violet,
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 96),
        children: [
          _search('Rechercher un rôle', (v) => setState(() => _roleQuery = v)),
          const SizedBox(height: 10),
          if (_roles.isEmpty)
            _empty(
              Icons.badge_outlined,
              'Aucun rôle pour l\'instant',
              "Les rôles de l'application apparaissent ici automatiquement dès que le serveur est à jour.",
            ),
          ...roles.map(_roleCard),
        ],
      ),
    );
  }

  Widget _roleCard(AccessRole r) {
    final apps = _catalog!.appsFor(r.permissions);
    final main = apps.isEmpty ? 'admin' : apps.first.id;
    final palette = AccessColors.app(main);
    final isFull = r.permissions.length == _catalog!.permissions.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _openRole(r),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                AccessInitials(
                  text: r.name,
                  background: isFull ? AccessColors.ink : palette.tint,
                  foreground: isFull ? Colors.white : palette.ink,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              r.name,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                            ),
                          ),
                          if (!r.isActive) ...[
                            const SizedBox(width: 6),
                            const Text('inactif', style: TextStyle(fontSize: 12, color: AccessColors.muted)),
                          ],
                          if (r.isSystem) ...[const SizedBox(width: 6), const AccessAutoBadge()],
                        ],
                      ),
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: apps.isEmpty
                            ? [
                                const Text(
                                  'Aucune permission',
                                  style: TextStyle(fontSize: 12, color: AccessColors.muted),
                                ),
                              ]
                            : apps.map((a) => AccessAppPill(appId: a.id, label: _short(a))).toList(),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('${r.accountsCount}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                    const Text('comptes', style: TextStyle(fontSize: 11, color: AccessColors.muted)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  String _short(AccessApp a) => a.id == 'rj'
      ? 'Rapport'
      : a.id == 'usine'
      ? 'Usine'
      : a.id == 'admin'
      ? 'Admin'
      : a.label;

  // --- Comptes ------------------------------------------------------------------------------
  Widget _accountsTab() {
    final q = _accountQuery.toLowerCase();
    final list = _accounts
        .where((a) => a.name.toLowerCase().contains(q))
        .where((a) => _accountFilter == 'all' || a.accountType == _accountFilter)
        .toList();
    return RefreshIndicator(
      color: AccessColors.violet,
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
        children: [
          _search('Rechercher un compte', (v) => setState(() => _accountQuery = v)),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              for (final f in const [
                ['all', 'Tous'],
                ['user', 'Fermes'],
                ['usine_user', 'Usine'],
              ])
                ChoiceChip(
                  label: Text(f[1]),
                  selected: _accountFilter == f[0],
                  selectedColor: AccessColors.violetTint,
                  labelStyle: TextStyle(
                    color: _accountFilter == f[0] ? AccessColors.violetDark : AccessColors.ink,
                    fontWeight: FontWeight.w600,
                  ),
                  onSelected: (_) => setState(() => _accountFilter = f[0]),
                ),
            ],
          ),
          const SizedBox(height: 8),
          ...list.map(_accountTile),
          if (list.isEmpty) _empty(Icons.person_search_rounded, 'Aucun compte trouvé', ''),
        ],
      ),
    );
  }

  Widget _accountTile(AccessAccount a) {
    final roles = a.assignmentsCount == 0
        ? 'Aucun rôle'
        : '${a.assignmentsCount} rôle${a.assignmentsCount > 1 ? 's' : ''}';
    final extra = a.overridesCount > 0 ? ' · ${a.overridesCount} exception${a.overridesCount > 1 ? 's' : ''}' : '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        child: ListTile(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
          leading: AccessInitials(
            text: a.name,
            round: true,
            background: a.isUsine ? AccessColors.app('usine').tint : AccessColors.violetTint,
            foreground: a.isUsine ? AccessColors.app('usine').ink : AccessColors.violetDark,
          ),
          title: Text(a.name, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(
            '${a.isUsine ? 'Compte usine' : 'Compte ferme'} · $roles$extra',
            style: TextStyle(color: a.assignmentsCount == 0 ? AccessColors.revokeFg : AccessColors.muted),
          ),
          trailing: a.isActive
              ? const Icon(Icons.chevron_right_rounded, color: AccessColors.muted)
              : const Text('désactivé', style: TextStyle(fontSize: 12, color: AccessColors.muted)),
          onTap: () => _openAccount(a),
        ),
      ),
    );
  }

  // --- Fermes & salles ------------------------------------------------------------------------
  Widget _farmsTab() => RefreshIndicator(
    color: AccessColors.violet,
    onRefresh: _load,
    child: ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 96),
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 0, 4, 10),
          child: Text(
            'Les rapports, pesées et stocks sont liés au nom de la ferme et de la salle : '
            'ici on crée et on ajoute, on ne renomme pas.',
            style: TextStyle(fontSize: 12, color: AccessColors.muted, height: 1.4),
          ),
        ),
        if (_farms.isEmpty)
          _empty(Icons.agriculture_rounded, 'Aucune ferme', 'Créez la première avec le bouton en bas.'),
        ..._farms.map(_farmCard),
      ],
    ),
  );

  Widget _farmCard(Farm f) {
    final users = _accounts.where((a) => a.farmId == f.id).length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AccessCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(f.name, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
                ),
                if (f.isProduction)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AccessColors.app('rj').tint,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'En production',
                      style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: AccessColors.app('rj').ink),
                    ),
                  ),
                IconButton(
                  tooltip: 'Ajouter une salle à ${f.name}',
                  icon: const Icon(Icons.add_circle_outline_rounded, color: AccessColors.violet),
                  onPressed: () => _addRoom(f),
                ),
              ],
            ),
            Text(
              '${f.rooms.length} salle${f.rooms.length > 1 ? 's' : ''} · $users compte${users > 1 ? 's' : ''} rattaché${users > 1 ? 's' : ''}',
              style: const TextStyle(fontSize: 12, color: AccessColors.muted),
            ),
            if (f.rooms.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: f.rooms
                    .map(
                      (r) => Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF0F2EF),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(r, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      ),
                    )
                    .toList(),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _createFarm() async {
    final name = TextEditingController();
    final rooms = <String>[];
    final room = TextEditingController();
    var production = false;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          void addRoom() {
            final v = room.text.trim();
            if (v.isEmpty || rooms.any((r) => r.toLowerCase() == v.toLowerCase())) return;
            setSheet(() => rooms.add(v));
            room.clear();
          }

          return Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Nouvelle ferme', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 16),
                  TextField(
                    controller: name,
                    autofocus: true,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(labelText: 'Nom de la ferme', border: OutlineInputBorder()),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: room,
                          decoration: const InputDecoration(
                            labelText: 'Ajouter une salle',
                            border: OutlineInputBorder(),
                          ),
                          onSubmitted: (_) => addRoom(),
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        style: IconButton.styleFrom(
                          backgroundColor: AccessColors.violet,
                          minimumSize: const Size(52, 52),
                        ),
                        tooltip: 'Ajouter la salle',
                        onPressed: addRoom,
                        icon: const Icon(Icons.add_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: rooms
                        .map((r) => InputChip(label: Text(r), onDeleted: () => setSheet(() => rooms.remove(r))))
                        .toList(),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: production,
                    activeThumbColor: Colors.white,
                    activeTrackColor: AccessColors.violet,
                    title: const Text('En production'),
                    subtitle: const Text('Sinon le rapport journalier ne demande que l\'eau'),
                    onChanged: (v) => setSheet(() => production = v),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: AccessColors.violet,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: () {
                        if (room.text.trim().isNotEmpty) addRoom();
                        if (name.text.trim().isEmpty) return;
                        popOnce(ctx, true);
                      },
                      child: const Text('Créer la ferme', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await runBlocking(context, () => _api.createFarm(name.text.trim(), rooms, production));
      if (!mounted) return;
      accessSnack(context, 'Ferme « ${name.text.trim()} » créée');
      _load();
    } catch (e) {
      if (mounted) accessSnack(context, e.toString(), error: true);
    }
  }

  Future<void> _addRoom(Farm f) async {
    final ctrl = TextEditingController();
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Nouvelle salle · ${f.name}'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Nom de la salle', border: OutlineInputBorder()),
          onSubmitted: (t) => popOnce(ctx, t),
        ),
        actions: [
          TextButton(onPressed: () => popOnce(ctx), child: const Text('Annuler')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AccessColors.violet),
            onPressed: () => popOnce(ctx, ctrl.text),
            child: const Text('Ajouter'),
          ),
        ],
      ),
    );
    final room = v?.trim() ?? '';
    if (room.isEmpty || f.id == null || !mounted) return;
    try {
      await runBlocking(context, () => _api.addRoom(f.id!, room));
      if (!mounted) return;
      accessSnack(context, 'Salle « $room » ajoutée à ${f.name}');
      _load();
    } catch (e) {
      if (mounted) accessSnack(context, e.toString(), error: true);
    }
  }

  Widget _empty(IconData icon, String title, String subtitle) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
    child: Column(
      children: [
        Icon(icon, size: 40, color: AccessColors.switchOff),
        const SizedBox(height: 10),
        Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
        if (subtitle.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AccessColors.muted, fontSize: 13),
          ),
        ],
      ],
    ),
  );
}
