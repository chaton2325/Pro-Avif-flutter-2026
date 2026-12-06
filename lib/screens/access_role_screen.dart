import 'package:flutter/material.dart';
import '../models/access.dart';
import '../models/farm.dart';
import '../models/usine.dart';
import '../services/access_service.dart';
import '../utils/access_colors.dart';
import '../widgets/access_widgets.dart';
import '../widgets/blocking_loader.dart';
import 'access_role_members_screen.dart';

/// Création / modification d'un rôle : une section dépliable par application, un
/// interrupteur par permission. Les permissions « sensibles » demandent une confirmation.
/// Renvoie true (Navigator.pop) si quelque chose a été enregistré ou supprimé.
class AccessRoleScreen extends StatefulWidget {
  final AccessCatalog catalog;
  final AccessRole? role; // null = nouveau rôle
  final List<AccessRole> allRoles;
  // Pour ouvrir les comptes du rôle depuis « Comptes & historique ».
  final List<AccessAccount> accounts;
  final List<Farm> farms;
  final List<Usine> usines;

  const AccessRoleScreen({
    super.key,
    required this.catalog,
    this.role,
    this.allRoles = const [],
    this.accounts = const [],
    this.farms = const [],
    this.usines = const [],
  });

  @override
  State<AccessRoleScreen> createState() => _AccessRoleScreenState();
}

class _AccessRoleScreenState extends State<AccessRoleScreen> {
  late final TextEditingController _name = TextEditingController(text: widget.role?.name ?? '');
  late final TextEditingController _desc = TextEditingController(text: widget.role?.description ?? '');
  late final Set<String> _perms = {...?widget.role?.permissions};
  late bool _active = widget.role?.isActive ?? true;
  final Set<String> _open = {};
  bool _dirty = false;
  bool _saving = false;

  bool get _isNew => widget.role?.id == null;
  // Plus aucun rôle n'est en lecture seule : un rôle de poste usine se modifie ici aussi
  // (le serveur réécrit le poste). Gardé pour un éventuel rôle verrouillé plus tard.
  bool get _readOnly => false;
  // Administrateur général : a déjà toutes les permissions, rien à cocher.
  bool get _permsLocked => _readOnly || (widget.role?.isSuperAdmin ?? false);

  String? get _systemNote {
    final r = widget.role;
    if (r == null || !r.isSystem) return null;
    if (r.isPosteMirror) {
      return 'Repris automatiquement du poste usine du même nom. Ce que vous cochez ici est aussi '
          "enregistré dans le poste (Usine › Postes), donc appliqué dans l'app usine. Vous pouvez "
          "aussi lui donner des permissions d'autres applis (Pesées, Rapport journalier).";
    }
    if (r.isSuperAdmin) {
      return "Rôle de l'application : il a toujours toutes les permissions, y compris celles ajoutées plus tard. "
          'Les comptes « admin » le reçoivent automatiquement.';
    }
    return "Rôle de l'application, attribué automatiquement selon le rôle choisi dans l'écran Utilisateurs. "
        'Vous pouvez ajuster ses permissions ici.';
  }

  @override
  void initState() {
    super.initState();
    // Ouvre d'office les applis où le rôle a déjà des droits (ou toutes pour un nouveau).
    for (final a in widget.catalog.apps) {
      if (_isNew || widget.catalog.permsOf(a.id).any((p) => _perms.contains(p.key))) _open.add(a.id);
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    super.dispose();
  }

  void _touch() => setState(() => _dirty = true);

  void _openMembers() => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => AccessRoleMembersScreen(
        role: widget.role!,
        catalog: widget.catalog,
        roles: widget.allRoles,
        accounts: widget.accounts,
        farms: widget.farms,
        usines: widget.usines,
      ),
    ),
  );

  Future<bool> _confirmSensitive(List<PermissionDef> perms) async {
    if (perms.isEmpty) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Permission sensible'),
        content: Text(
          '${perms.map((p) => '• ${p.label}').join('\n')}\n\n'
          'Elle touche aux coûts, aux valeurs de départ ou aux comptes. '
          'Tous les comptes ayant ce rôle la recevront.',
        ),
        actions: [
          TextButton(onPressed: () => popOnce(ctx, false), child: const Text('Annuler')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AccessColors.violet),
            onPressed: () => popOnce(ctx, true),
            child: const Text('Accorder'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  /// Fermes / usines choisies au moment de cocher, appliquées à l'enregistrement
  /// ('farm' | 'usine' → ids). [_fillMissing] : seulement aux comptes qui n'en ont pas ;
  /// [_replaceAll] : à tous les comptes du rôle (ils avaient tous les mêmes).
  final Map<String, List<String>> _fillMissing = {};
  final Map<String, List<String>> _replaceAll = {};
  final Set<String> _asked = {};
  List<RoleMember>? _members;

  String? _placeKind(String appId) {
    final k = widget.catalog.app(appId)?.scope;
    return k == 'farm' || k == 'usine' ? k : null;
  }

  List<String> _ids(RoleMember m, String kind) => kind == 'farm' ? m.scope.farmIds : m.scope.usineIds;

  List<RoleMember> _missing(String kind) =>
      (_members ?? const <RoleMember>[]).where((m) => !m.scope.all && _ids(m, kind).isEmpty).toList();

  String _placesText(RoleMember m, String kind) {
    if (m.scope.all) return kind == 'farm' ? 'toutes les fermes' : 'toutes les usines';
    final ids = _ids(m, kind);
    if (ids.isEmpty) return kind == 'farm' ? 'aucune ferme' : 'aucune usine';
    final names = kind == 'farm'
        ? ids.map((id) => widget.farms.where((f) => f.id == id).map((f) => f.name).firstOrNull ?? '?')
        : ids.map((id) => widget.usines.where((u) => u.id == id).map((u) => u.name).firstOrNull ?? '?');
    return names.join(', ');
  }

  /// Quand on coche une permission de ferme (Pesées, Rapport) ou d'usine sur un rôle qui a
  /// des comptes : on demande OÙ (une fois par type et par visite de l'écran). Rien n'est
  /// demandé pour l'administration ni pour un rôle sans comptes. false = l'admin annule.
  Future<bool> _ensurePlaces(String appId) async {
    final kind = _placeKind(appId);
    if (kind == null || _isNew || _asked.contains(kind)) return true;
    try {
      _members ??= await runBlocking(context, () => AccessService.instance.roleMembers(widget.role!.id!));
    } catch (e) {
      if (mounted) accessSnack(context, e.toString(), error: true);
      return false;
    }
    final members = _members!;
    if (members.isEmpty || !mounted) return mounted;
    final roleName = _name.text.trim().isEmpty ? 'ce rôle' : _name.text.trim();
    final missing = _missing(kind);
    if (missing.isNotEmpty) {
      final picked = await _askPlaces(roleName, kind, members: members, missing: missing);
      if (picked == null) return false;
      _fillMissing[kind] = picked;
    } else {
      // Tous ont déjà une ferme : on montre lesquelles. S'ils ont tous les mêmes, on peut
      // les changer ici ; sinon chacun garde les siennes (à changer dans sa fiche).
      final first = {..._ids(members.first, kind)};
      final same = members.every(
        (m) => !m.scope.all && _ids(m, kind).length == first.length && first.containsAll(_ids(m, kind)),
      );
      final picked = await _askPlaces(
        roleName,
        kind,
        members: members,
        missing: const [],
        prefill: same ? first.toList() : null,
      );
      if (picked == null) return false;
      if (same && !(picked.length == first.length && first.containsAll(picked))) _replaceAll[kind] = picked;
    }
    _asked.add(kind);
    return true;
  }

  Future<void> _toggle(PermissionDef p, bool on) async {
    if (on && p.sensitive && !await _confirmSensitive([p])) return;
    if (on && !await _ensurePlaces(p.key.split('.').first)) return;
    setState(() => on ? _perms.add(p.key) : _perms.remove(p.key));
    _touch();
  }

  Future<void> _setAll(String appId, bool on) async {
    final items = widget.catalog.permsOf(appId);
    if (on && !await _confirmSensitive(items.where((p) => p.sensitive && !_perms.contains(p.key)).toList())) return;
    if (on && !await _ensurePlaces(appId)) return;
    setState(() {
      for (final p in items) {
        on ? _perms.add(p.key) : _perms.remove(p.key);
      }
    });
    _touch();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      accessSnack(context, 'Donnez un nom au rôle', error: true);
      return;
    }
    setState(() => _saving = true);
    try {
      await AccessService.instance.saveRole(
        AccessRole(
          id: widget.role?.id,
          name: name,
          description: _desc.text.trim(),
          permissions: _perms,
          isActive: _active,
        ),
      );
      if (!mounted) return;
      if (!_isNew) await _applyPendingPlaces();
      if (!mounted) return;
      accessSnack(context, _isNew ? 'Rôle « $name » créé' : 'Rôle « $name » enregistré');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) accessSnack(context, e.toString(), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// À l'enregistrement : applique les fermes / usines choisies en cochant — seulement si
  /// le rôle garde des permissions de ce type.
  Future<void> _applyPendingPlaces() async {
    final kinds = widget.catalog.appsFor(_perms).map((a) => a.scope).toSet();
    for (final kind in {..._fillMissing.keys, ..._replaceAll.keys}) {
      if (!kinds.contains(kind)) continue;
      final targets = _replaceAll.containsKey(kind) ? (_members ?? const <RoleMember>[]) : _missing(kind);
      final picked = _replaceAll[kind] ?? _fillMissing[kind]!;
      for (final m in targets) {
        await AccessService.instance.updateScope(
          m.assignmentId,
          AccessScope(
            farmIds: kind == 'farm' ? picked : m.scope.farmIds,
            usineIds: kind == 'usine' ? picked : m.scope.usineIds,
          ),
        );
      }
    }
  }

  /// Fenêtre « Sur quelle(s) ferme(s) ? ». Renvoie les ids choisis, [] si on garde les
  /// fermes propres à chaque compte, null si l'admin annule (la case reste décochée).
  Future<List<String>?> _askPlaces(
    String roleName,
    String kind, {
    required List<RoleMember> members,
    required List<RoleMember> missing,
    List<String>? prefill,
  }) {
    final isFarm = kind == 'farm';
    final word = isFarm ? 'ferme' : 'usine';
    // Modifiable : des comptes sans ferme, ou tous les comptes ont les mêmes fermes.
    final editable = missing.isNotEmpty || prefill != null;
    var scope = AccessScope(
      farmIds: isFarm ? (prefill ?? const []) : const [],
      usineIds: isFarm ? const [] : (prefill ?? const []),
    );
    final shown = members.take(8).toList();
    return showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final chosen = isFarm ? scope.farmIds : scope.usineIds;
          final String intro;
          if (missing.isNotEmpty) {
            intro =
                "${isFarm ? 'Les pesées et le rapport journalier se font sur une ferme.' : 'Cette permission se rapporte à une usine.'} "
                "${missing.length > 1 ? '${missing.length} comptes de ce rôle ne sont rattachés' : "Un compte de ce rôle n'est rattaché"} "
                "à aucune $word : choisissez où ${missing.length > 1 ? 'ils peuvent' : 'il peut'} l'utiliser.";
          } else if (prefill != null) {
            intro =
                "La permission vaudra sur ${isFarm ? 'les fermes' : 'les usines'} cochées ci-dessous pour "
                "${members.length > 1 ? 'les ${members.length} comptes' : 'le compte'} de ce rôle. Modifiez-les si besoin.";
          } else {
            intro =
                "Chaque compte de ce rôle a déjà ses ${word}s : la permission vaudra sur celles-ci. "
                "Pour en changer, ouvrez la fiche du compte (onglet Comptes).";
          }
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        isFarm ? 'Sur quelle(s) ferme(s) ?' : 'Sur quelle(s) usine(s) ?',
                        style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                      ),
                      Text('Rôle « $roleName »', style: const TextStyle(color: AccessColors.muted)),
                      const SizedBox(height: 8),
                      AccessInfoBanner(text: intro),
                      const SizedBox(height: 8),
                      // Où en est chaque compte aujourd'hui.
                      for (final m in shown)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                _ids(m, kind).isEmpty && !m.scope.all
                                    ? Icons.error_outline_rounded
                                    : Icons.check_circle_outline_rounded,
                                size: 18,
                                color: _ids(m, kind).isEmpty && !m.scope.all
                                    ? AccessColors.revokeFg
                                    : AccessColors.grantFg,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text.rich(
                                  TextSpan(
                                    children: [
                                      TextSpan(
                                        text: m.accountName,
                                        style: const TextStyle(fontWeight: FontWeight.w700),
                                      ),
                                      TextSpan(text: ' · ${_placesText(m, kind)}'),
                                    ],
                                  ),
                                  style: const TextStyle(fontSize: 13),
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (members.length > shown.length)
                        Text(
                          'et ${members.length - shown.length} autre(s)…',
                          style: const TextStyle(fontSize: 12.5, color: AccessColors.muted),
                        ),
                      if (editable) ...[
                        const SizedBox(height: 8),
                        AccessScopeEditor(
                          scope: scope,
                          farms: widget.farms,
                          usines: widget.usines,
                          showFarms: isFarm,
                          showUsines: !isFarm,
                          onChanged: (v) =>
                              setSheet(() => scope = AccessScope(farmIds: v.farmIds, usineIds: v.usineIds)),
                        ),
                      ],
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: AccessColors.violet,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          onPressed: editable && chosen.isEmpty
                              ? null
                              : () => popOnce(ctx, editable ? chosen : const <String>[]),
                          child: const Text('Valider', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                        ),
                      ),
                      Center(
                        child: TextButton(
                          onPressed: () => popOnce<List<String>>(ctx),
                          child: const Text('Annuler (ne pas cocher)', style: TextStyle(color: AccessColors.muted)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _duplicate() async {
    var name = '${widget.role!.name} (copie)';
    var i = 2;
    while (widget.allRoles.any((r) => r.name.toLowerCase() == name.toLowerCase())) {
      name = '${widget.role!.name} (copie $i)';
      i++;
    }
    final copy = AccessRole(name: name, description: _desc.text.trim(), permissions: {..._perms});
    final changed = await Navigator.pushReplacement<bool, bool>(
      context,
      MaterialPageRoute(
        builder: (_) => AccessRoleScreen(
          catalog: widget.catalog,
          role: copy,
          allRoles: widget.allRoles,
          accounts: widget.accounts,
          farms: widget.farms,
          usines: widget.usines,
        ),
      ),
      result: false,
    );
    if (changed == true && mounted) Navigator.pop(context, true);
  }

  Future<void> _delete() async {
    final role = widget.role!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Supprimer « ${role.name} » ?'),
        content: Text(
          role.accountsCount > 0
              ? 'Ce rôle est encore affecté à ${role.accountsCount} compte(s). Retirez-le d\'abord depuis l\'onglet Comptes.'
              : 'Le rôle sera supprimé définitivement.',
        ),
        actions: [
          TextButton(onPressed: () => popOnce(ctx, false), child: const Text('Annuler')),
          if (role.accountsCount == 0)
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AccessColors.revokeFg),
              onPressed: () => popOnce(ctx, true),
              child: const Text('Supprimer'),
            ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await runBlocking(context, () => AccessService.instance.deleteRole(role.id!));
      if (!mounted) return;
      accessSnack(context, 'Rôle supprimé');
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) accessSnack(context, e.toString(), error: true);
    }
  }

  Future<bool> _confirmLeave() async {
    if (!_dirty) return true;
    final leave = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Quitter sans enregistrer ?'),
        content: const Text('Les changements de ce rôle seront perdus.'),
        actions: [
          TextButton(onPressed: () => popOnce(ctx, false), child: const Text('Rester')),
          TextButton(onPressed: () => popOnce(ctx, true), child: const Text('Quitter')),
        ],
      ),
    );
    return leave == true;
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.catalog.permissions.length;
    final count = _perms.length;
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmLeave() && context.mounted) Navigator.pop(context, false);
      },
      child: Scaffold(
        backgroundColor: AccessColors.surface,
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.white,
          foregroundColor: AccessColors.ink,
          title: Text(
            _isNew ? 'Nouveau rôle' : 'Rôle',
            style: const TextStyle(fontSize: 15, color: AccessColors.muted),
          ),
          actions: [
            if (!_isNew)
              PopupMenuButton<String>(
                tooltip: 'Plus d\'actions',
                onSelected: (v) => v == 'dup' ? _duplicate() : _delete(),
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'dup', child: Text('Dupliquer le rôle')),
                  if (!(widget.role?.isSystem ?? false))
                    const PopupMenuItem(
                      value: 'del',
                      child: Text('Supprimer le rôle', style: TextStyle(color: AccessColors.revokeFg)),
                    ),
                ],
              ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.only(bottom: 24),
          children: [
            Container(
              color: Colors.white,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.role?.isSystem ?? false)
                    const Padding(
                      padding: EdgeInsets.only(bottom: 4),
                      child: AccessAutoBadge(label: "RÔLE DE L'APPLICATION"),
                    ),
                  TextField(
                    controller: _name,
                    readOnly: _readOnly,
                    onChanged: (_) => _touch(),
                    style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                    decoration: const InputDecoration(hintText: 'Nom du rôle', border: InputBorder.none, isDense: true),
                  ),
                  TextField(
                    controller: _desc,
                    readOnly: _readOnly,
                    onChanged: (_) => _touch(),
                    maxLines: null,
                    style: const TextStyle(fontSize: 14, color: Color(0xFF3D4842)),
                    decoration: const InputDecoration(
                      hintText: 'À quoi sert ce rôle ? (facultatif)',
                      border: InputBorder.none,
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (!_isNew) _chip('${widget.role!.accountsCount} comptes'),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        decoration: BoxDecoration(
                          color: AccessColors.violetTint,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '$count / $total permissions',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: AccessColors.violetDark,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _active,
                    activeThumbColor: Colors.white,
                    activeTrackColor: AccessColors.violet,
                    title: const Text('Rôle actif', style: TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: const Text('Inactif : ses comptes perdent ces permissions sans être désaffectés'),
                    onChanged: _permsLocked
                        ? null
                        : (v) {
                            setState(() => _active = v);
                            _touch();
                          },
                  ),
                ],
              ),
            ),
            if (_systemNote != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: AccessInfoBanner(text: _systemNote!),
              ),
            const SizedBox(height: 12),
            if (!_isNew)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: AccessCard(
                  padding: EdgeInsets.zero,
                  child: ListTile(
                    onTap: _openMembers,
                    leading: const CircleAvatar(
                      backgroundColor: AccessColors.violetTint,
                      child: Icon(Icons.groups_2_outlined, color: AccessColors.violetDark),
                    ),
                    title: Text(
                      '${widget.role!.accountsCount} compte${widget.role!.accountsCount > 1 ? 's' : ''} avec ce rôle',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                    subtitle: const Text(
                      "Voir les comptes et l'historique des ajouts / retraits",
                      style: TextStyle(fontSize: 12.5, color: AccessColors.muted),
                    ),
                    trailing: const Icon(Icons.chevron_right_rounded, color: AccessColors.muted),
                  ),
                ),
              ),
            ...widget.catalog.apps.map(_appSection),
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Text(
                'Les badges « Sensible » marquent ce qui touche aux coûts, aux valeurs de départ ou aux '
                'comptes : une confirmation est demandée avant de les accorder.',
                style: TextStyle(fontSize: 12, color: AccessColors.muted, height: 1.4),
              ),
            ),
          ],
        ),
        bottomNavigationBar: _readOnly
            ? null
            : SafeArea(
                child: Container(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    border: Border(top: BorderSide(color: AccessColors.border)),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (_dirty && !_isNew && widget.role!.accountsCount > 0)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            'Modifié · s\'appliquera aux ${widget.role!.accountsCount} comptes',
                            style: const TextStyle(fontSize: 12, color: Color(0xFF3D4842)),
                          ),
                        ),
                      SizedBox(
                        width: double.infinity,
                        height: 52,
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: AccessColors.violet,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                          onPressed: _saving ? null : _save,
                          child: _saving
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                                )
                              : Text(
                                  _isNew ? 'Créer le rôle' : 'Enregistrer',
                                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }

  Widget _chip(String text) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(color: const Color(0xFFF0F2EF), borderRadius: BorderRadius.circular(999)),
    child: Text(text, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
  );

  Widget _appSection(AccessApp app) {
    final items = widget.catalog.permsOf(app.id);
    final n = items.where((p) => _perms.contains(p.key)).length;
    final full = n == items.length;
    final open = _open.contains(app.id);
    final palette = AccessColors.app(app.id);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: AccessCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => setState(() => open ? _open.remove(app.id) : _open.add(app.id)),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: n > 0 ? palette.color : palette.tint,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(palette.icon, color: n > 0 ? Colors.white : palette.ink, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(app.label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                          const SizedBox(height: 2),
                          Text(
                            n == 0 ? 'Aucun accès' : '$n sur ${items.length} autorisées',
                            style: const TextStyle(fontSize: 12, color: AccessColors.muted),
                          ),
                        ],
                      ),
                    ),
                    AnimatedRotation(
                      turns: open ? 0.5 : 0,
                      duration: const Duration(milliseconds: 180),
                      child: const Icon(Icons.expand_more_rounded, color: Color(0xFF3D4842)),
                    ),
                  ],
                ),
              ),
            ),
            if (open)
              Container(
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: Color(0xFFEEF1EE))),
                ),
                padding: const EdgeInsets.fromLTRB(14, 0, 6, 2),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ...items.map(
                      (p) => AccessSwitchRow(
                        perm: p,
                        value: _perms.contains(p.key),
                        onChanged: _permsLocked ? null : (v) => _toggle(p, v),
                      ),
                    ),
                    if (!_permsLocked)
                      TextButton(
                        style: TextButton.styleFrom(foregroundColor: AccessColors.violet, padding: EdgeInsets.zero),
                        onPressed: () => _setAll(app.id, !full),
                        child: Text(
                          full ? 'Tout retirer' : 'Tout autoriser',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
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
