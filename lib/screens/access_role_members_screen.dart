import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../models/access.dart';
import '../models/farm.dart';
import '../models/usine.dart';
import '../services/access_service.dart';
import '../utils/access_colors.dart';
import '../widgets/access_widgets.dart';
import '../widgets/blocking_loader.dart';
import 'access_account_screen.dart';
import 'access_new_account_sheet.dart';

/// Comptes d'un rôle : ceux qui l'ont aujourd'hui, et l'historique des mouvements (ajouté,
/// retiré, périmètre changé), qu'ils viennent de la console ou des anciens écrans de l'app.
class AccessRoleMembersScreen extends StatefulWidget {
  final AccessRole role;
  final AccessCatalog catalog;
  final List<AccessRole> roles;
  final List<AccessAccount> accounts;
  final List<Farm> farms;
  final List<Usine> usines;

  const AccessRoleMembersScreen({
    super.key,
    required this.role,
    required this.catalog,
    this.roles = const [],
    this.accounts = const [],
    this.farms = const [],
    this.usines = const [],
  });

  @override
  State<AccessRoleMembersScreen> createState() => _AccessRoleMembersScreenState();
}

class _AccessRoleMembersScreenState extends State<AccessRoleMembersScreen> {
  static const _pageSize = 30;
  final _api = AccessService.instance;
  final _dateFmt = DateFormat('dd/MM/yyyy à HH:mm');

  List<RoleMember>? _members;
  final List<RoleHistoryEntry> _history = [];
  int _historyTotal = 0;
  bool _loadingMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([
        _api.roleMembers(widget.role.id!),
        _api.roleHistory(widget.role.id!, limit: _pageSize),
      ]);
      if (!mounted) return;
      final (total, page) = results[1] as (int, List<RoleHistoryEntry>);
      setState(() {
        _members = results[0] as List<RoleMember>;
        _history
          ..clear()
          ..addAll(page);
        _historyTotal = total;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore) return; // pas de double chargement
    setState(() => _loadingMore = true);
    try {
      final (total, page) = await _api.roleHistory(widget.role.id!, skip: _history.length, limit: _pageSize);
      if (!mounted) return;
      setState(() {
        _history.addAll(page);
        _historyTotal = total;
      });
    } catch (e) {
      if (mounted) accessSnack(context, e.toString());
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  AccessAccount? _account(String id) {
    for (final a in widget.accounts) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// Ouvre la fiche du compte (affectations, exceptions) ; au retour, la liste est relue.
  Future<void> _openAccount(String accountId) async {
    final account = _account(accountId);
    if (account == null) {
      accessSnack(context, "Ce compte n'existe plus");
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AccessAccountScreen(
          account: account,
          catalog: widget.catalog,
          roles: widget.roles,
          farms: widget.farms,
          usines: widget.usines,
        ),
      ),
    );
    if (mounted) _load();
  }

  /// Ajouter des comptes à ce rôle : en créer un nouveau, ou en choisir parmi les existants.
  Future<void> _add() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                'Ajouter au rôle « ${widget.role.name} »',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.person_add_alt_1_rounded, color: AccessColors.violet),
              title: const Text('Créer un nouveau compte', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text('Nom, mot de passe : il aura ce rôle'),
              onTap: () => popOnce(ctx, 'new'),
            ),
            ListTile(
              leading: const Icon(Icons.group_add_outlined, color: AccessColors.violet),
              title: const Text('Choisir des comptes existants', style: TextStyle(fontWeight: FontWeight.w700)),
              subtitle: const Text('Cochez une ou plusieurs personnes'),
              onTap: () => popOnce(ctx, 'existing'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'new') {
      final created = await showAccessNewAccountSheet(
        context,
        catalog: widget.catalog,
        roles: widget.roles.isEmpty ? [widget.role] : widget.roles,
        farms: widget.farms,
        usines: widget.usines,
        roleId: widget.role.id,
      );
      if (created != null && mounted) _load();
      return;
    }
    await _addExisting();
  }

  Future<void> _addExisting() async {
    final List<AccessAccount> all;
    try {
      all = await runBlocking(context, () => _api.accounts());
    } catch (e) {
      if (mounted) accessSnack(context, e.toString(), error: true);
      return;
    }
    if (!mounted) return;
    final have = {for (final m in _members ?? const <RoleMember>[]) m.accountId};
    final candidates = all.where((a) => a.isActive && !have.contains(a.id)).toList();
    if (candidates.isEmpty) {
      accessSnack(context, 'Tous les comptes actifs ont déjà ce rôle');
      return;
    }
    final kinds = widget.catalog.appsFor(widget.role.permissions).map((a) => a.scope).toSet();
    final picked = await showModalBottomSheet<(List<AccessAccount>, AccessScope)>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      builder: (_) => _PickAccountsSheet(
        role: widget.role,
        accounts: candidates,
        farms: widget.farms,
        usines: widget.usines,
        showFarms: kinds.contains('farm'),
        showUsines: kinds.contains('usine'),
      ),
    );
    if (picked == null || !mounted) return;
    final (accounts, scope) = picked;
    final names = accounts.map((a) => a.name).toList();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Affecter ce rôle ?'),
        content: Text(
          'Êtes-vous sûr de vouloir donner le rôle « ${widget.role.name} » à '
          '${names.length > 1 ? 'ces ${names.length} comptes' : 'ce compte'} : ${names.join(', ')} ?',
        ),
        actions: [
          TextButton(onPressed: () => popOnce(ctx, false), child: const Text('Annuler')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AccessColors.violet),
            onPressed: () => popOnce(ctx, true),
            child: const Text('Oui, affecter'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    final failed = <String>[];
    await runBlocking(context, () async {
      for (final a in accounts) {
        try {
          await _api.assign(a, widget.role.id!, scope);
        } catch (e) {
          failed.add('${a.name} : $e');
        }
      }
    });
    if (!mounted) return;
    await _load();
    if (!mounted) return;
    if (failed.isEmpty) {
      accessSnack(context, '${accounts.length} compte(s) ajouté(s) au rôle « ${widget.role.name} »');
    } else {
      accessSnack(context, 'Non ajouté(s) — ${failed.join(' · ')}', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final members = _members;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: AccessColors.surface,
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          foregroundColor: AccessColors.ink,
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(widget.role.name, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
              const Text('Comptes & historique', style: TextStyle(fontSize: 12.5, color: AccessColors.muted)),
            ],
          ),
          bottom: TabBar(
            labelColor: AccessColors.violetDark,
            unselectedLabelColor: AccessColors.muted,
            indicatorColor: AccessColors.violet,
            labelStyle: const TextStyle(fontWeight: FontWeight.w700),
            tabs: [
              Tab(text: members == null ? 'Comptes' : 'Comptes (${members.length})'),
              Tab(text: members == null ? 'Historique' : 'Historique ($_historyTotal)'),
            ],
          ),
        ),
        floatingActionButton: members == null || widget.role.systemKey == 'legacy:admin'
            ? null
            : FloatingActionButton.extended(
                backgroundColor: AccessColors.violet,
                foregroundColor: Colors.white,
                onPressed: _add,
                icon: const Icon(Icons.person_add_alt_1_rounded),
                label: const Text('Ajouter des comptes', style: TextStyle(fontWeight: FontWeight.w700)),
              ),
        body: _error != null
            ? _errorView()
            : members == null
            ? const Center(child: CircularProgressIndicator(color: AccessColors.violet))
            : TabBarView(children: [_membersTab(members), _historyTab()]),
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
            style: const TextStyle(color: AccessColors.revokeFg),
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

  Widget _empty(String text) => ListView(
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(32, 60, 32, 0),
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: const TextStyle(color: AccessColors.muted, height: 1.4),
        ),
      ),
    ],
  );

  // --- Comptes actuels -------------------------------------------------------------------
  Widget _membersTab(List<RoleMember> members) => RefreshIndicator(
    color: AccessColors.violet,
    onRefresh: _load,
    child: members.isEmpty
        ? _empty("Aucun compte n'a ce rôle pour l'instant.\nAppuyez sur « Ajouter des comptes ».")
        : ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: members.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (_, i) {
              final m = members[i];
              final palette = AccessColors.app(m.isUsine ? 'usine' : 'pesees');
              return AccessCard(
                padding: EdgeInsets.zero,
                child: ListTile(
                  contentPadding: const EdgeInsets.fromLTRB(12, 6, 8, 6),
                  onTap: () => _openAccount(m.accountId),
                  leading: AccessInitials(
                    text: AccessInitials.of(m.accountName),
                    background: palette.tint,
                    foreground: palette.ink,
                    round: true,
                  ),
                  title: Row(
                    children: [
                      Flexible(
                        child: Text(
                          m.accountName,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: m.isActive ? AccessColors.ink : AccessColors.muted,
                          ),
                        ),
                      ),
                      if (m.isLegacy) ...[const SizedBox(width: 6), const AccessAutoBadge()],
                    ],
                  ),
                  subtitle: Text(
                    [
                      m.isUsine ? 'Compte usine' : 'Compte ferme',
                      if (m.scopeLabel.isNotEmpty) m.scopeLabel,
                      if (m.since != null) 'depuis le ${DateFormat('dd/MM/yyyy').format(m.since!)}',
                      if (!m.isActive) 'compte désactivé',
                    ].join(' · '),
                    style: const TextStyle(fontSize: 12.5, color: AccessColors.muted),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded, color: AccessColors.muted),
                ),
              );
            },
          ),
  );

  // --- Historique ------------------------------------------------------------------------
  Widget _historyTab() => RefreshIndicator(
    color: AccessColors.violet,
    onRefresh: _load,
    child: _history.isEmpty
        ? _empty('Aucun mouvement enregistré pour ce rôle.')
        : ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final h in _history) _historyRow(h),
              if (_history.length < _historyTotal)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Center(
                    child: OutlinedButton.icon(
                      onPressed: _loadingMore ? null : _loadMore,
                      icon: _loadingMore
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2, color: AccessColors.violet),
                            )
                          : const Icon(Icons.expand_more_rounded),
                      label: Text('Voir plus (${_historyTotal - _history.length})'),
                    ),
                  ),
                ),
            ],
          ),
  );

  Widget _historyRow(RoleHistoryEntry h) {
    final (icon, bg, fg, verb) = switch (h.action) {
      'added' => (Icons.person_add_alt_1_rounded, AccessColors.grantBg, AccessColors.grantFg, 'ajouté'),
      'removed' => (Icons.person_remove_alt_1_rounded, AccessColors.revokeBg, AccessColors.revokeFg, 'retiré'),
      _ => (Icons.place_outlined, AccessColors.violetTint, AccessColors.violetDark, 'périmètre modifié'),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: AccessCard(
        padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 17,
              backgroundColor: bg,
              child: Icon(icon, size: 18, color: fg),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: h.accountName,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        TextSpan(
                          text: ' · $verb',
                          style: TextStyle(color: fg, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                    style: const TextStyle(fontSize: 14, color: AccessColors.ink),
                  ),
                  if (h.detail.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(h.detail, style: const TextStyle(fontSize: 12.5, color: AccessColors.ink)),
                    ),
                  const SizedBox(height: 3),
                  Text(
                    [if (h.at != null) 'le ${_dateFmt.format(h.at!)}', if (h.by.isNotEmpty) 'par ${h.by}'].join(' · '),
                    style: const TextStyle(fontSize: 12, color: AccessColors.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Choix de comptes existants (cases à cocher, recherche) et, si le rôle touche des fermes ou
/// des usines, le périmètre commun.
class _PickAccountsSheet extends StatefulWidget {
  final AccessRole role;
  final List<AccessAccount> accounts;
  final List<Farm> farms;
  final List<Usine> usines;
  final bool showFarms;
  final bool showUsines;

  const _PickAccountsSheet({
    required this.role,
    required this.accounts,
    required this.farms,
    required this.usines,
    required this.showFarms,
    required this.showUsines,
  });

  @override
  State<_PickAccountsSheet> createState() => _PickAccountsSheetState();
}

class _PickAccountsSheetState extends State<_PickAccountsSheet> {
  final Set<String> _ids = {};
  AccessScope _scope = const AccessScope();
  String _q = '';
  String? _error;

  void _ok() {
    String? err;
    if (_ids.isEmpty) {
      err = 'Cochez au moins un compte';
    } else if (!_scope.all && widget.showFarms && _scope.farmIds.isEmpty) {
      err = 'Choisissez au moins une ferme (ou « Toutes »)';
    } else if (!_scope.all && widget.showUsines && _scope.usineIds.isEmpty) {
      err = 'Choisissez au moins une usine (ou « Toutes »)';
    }
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    popOnce(context, (widget.accounts.where((a) => _ids.contains(a.id)).toList(), _scope));
  }

  @override
  Widget build(BuildContext context) {
    final q = _q.toLowerCase();
    final shown = widget.accounts.where((a) => q.isEmpty || a.name.toLowerCase().contains(q)).toList();
    return SizedBox(
      height: MediaQuery.of(context).size.height * .85,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Donner « ${widget.role.name} » à…',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            TextField(
              decoration: const InputDecoration(
                labelText: 'Rechercher un compte',
                prefixIcon: Icon(Icons.search_rounded),
                isDense: true,
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => _q = v.trim()),
            ),
            const SizedBox(height: 6),
            Expanded(
              child: ListView(
                children: [
                  for (final a in shown)
                    CheckboxListTile(
                      value: _ids.contains(a.id),
                      activeColor: AccessColors.violet,
                      contentPadding: EdgeInsets.zero,
                      title: Text(a.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                      subtitle: Text(a.accountType == 'usine_user' ? 'compte usine' : 'compte fermes & stock'),
                      onChanged: (v) => setState(() {
                        v == true ? _ids.add(a.id) : _ids.remove(a.id);
                        _error = null;
                      }),
                    ),
                  if (widget.showFarms || widget.showUsines) ...[
                    const SizedBox(height: 10),
                    const Text('Sur quel périmètre ?', style: TextStyle(fontWeight: FontWeight.w700)),
                    AccessScopeEditor(
                      scope: _scope,
                      farms: widget.farms,
                      usines: widget.usines,
                      showFarms: widget.showFarms,
                      showUsines: widget.showUsines,
                      onChanged: (s) => setState(() {
                        _scope = s;
                        _error = null;
                      }),
                    ),
                  ],
                ],
              ),
            ),
            if (_error != null) ...[
              Text(_error!, style: const TextStyle(color: AccessColors.revokeFg)),
              const SizedBox(height: 8),
            ],
            SizedBox(
              height: 52,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AccessColors.violet,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: _ok,
                child: Text(
                  _ids.isEmpty ? 'Ajouter' : 'Ajouter ${_ids.length} compte(s)',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
