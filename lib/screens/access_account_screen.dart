import 'package:flutter/material.dart';
import '../models/access.dart';
import '../models/farm.dart';
import '../models/usine.dart';
import '../services/access_service.dart';
import '../utils/access_colors.dart';
import '../widgets/access_widgets.dart';
import '../widgets/blocking_loader.dart';

/// Fiche d'un compte : ses affectations (rôle + périmètre), ses exceptions individuelles,
/// et le résultat calculé par le serveur (applis visibles, permissions effectives).
class AccessAccountScreen extends StatefulWidget {
  final AccessAccount account;
  final AccessCatalog catalog;
  final List<AccessRole> roles;
  final List<Farm> farms;
  final List<Usine> usines;

  const AccessAccountScreen({
    super.key,
    required this.account,
    required this.catalog,
    required this.roles,
    required this.farms,
    required this.usines,
  });

  @override
  State<AccessAccountScreen> createState() => _AccessAccountScreenState();
}

class _AccessAccountScreenState extends State<AccessAccountScreen> {
  final _api = AccessService.instance;
  bool _loading = true;
  String? _error;
  List<RoleAssignment> _assignments = [];
  List<PermissionOverride> _overrides = [];
  EffectiveAccess? _effective;

  AccessAccount get _acc => widget.account;
  late bool _active = widget.account.isActive;

  /// Désactiver (il ne peut plus se connecter) ou réactiver le compte.
  Future<void> _toggleActive() async {
    final off = _active;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(off ? 'Désactiver « ${_acc.name} » ?' : 'Réactiver « ${_acc.name} » ?'),
        content: Text(
          off
              ? "${_acc.name} ne pourra plus se connecter. Ses rôles, ses permissions et tout ce qu'il a saisi "
                    'sont gardés : vous pourrez le réactiver à tout moment.'
              : '${_acc.name} pourra de nouveau se connecter, avec ses rôles et permissions actuels.',
        ),
        actions: [
          TextButton(onPressed: () => popOnce(ctx, false), child: const Text('Annuler')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: off ? AccessColors.revokeFg : AccessColors.violet),
            onPressed: () => popOnce(ctx, true),
            child: Text(off ? 'Désactiver' : 'Réactiver'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await runBlocking(context, () => _api.setAccountActive(_acc, !off));
      if (!mounted) return;
      setState(() => _active = !off);
      accessSnack(context, off ? 'Compte désactivé : connexion bloquée' : 'Compte réactivé');
    } catch (e) {
      if (mounted) accessSnack(context, e.toString(), error: true);
    }
  }

  /// Supprimer le compte (définitif).
  Future<void> _deleteAccount() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Supprimer « ${_acc.name} » ?'),
        content: const Text(
          "Le compte, ses rôles et ses exceptions sont supprimés DÉFINITIVEMENT. Ce qu'il a saisi "
          '(rapports, mouvements…) reste, avec son nom.\n\n'
          "Pour couper l'accès sans rien perdre, préférez « Désactiver ».",
        ),
        actions: [
          TextButton(onPressed: () => popOnce(ctx, false), child: const Text('Annuler')),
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
      await runBlocking(context, () => _api.deleteAccount(_acc));
      if (!mounted) return;
      accessSnack(context, 'Compte « ${_acc.name} » supprimé');
      Navigator.pop(context);
    } catch (e) {
      if (mounted) accessSnack(context, e.toString(), error: true);
    }
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await Future.wait([
        _api.assignments(accountId: _acc.id),
        _api.overrides(_acc.id),
        _api.effective(_acc),
      ]);
      if (!mounted) return;
      setState(() {
        _assignments = r[0] as List<RoleAssignment>;
        _overrides = r[1] as List<PermissionOverride>;
        _effective = r[2] as EffectiveAccess;
        _loading = false;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    try {
      await runBlocking(context, action);
      if (!mounted) return;
      accessSnack(context, done);
      await _load();
    } catch (e) {
      if (mounted) accessSnack(context, e.toString(), error: true);
    }
  }

  AccessRole? _role(String id) => widget.roles.where((r) => r.id == id).firstOrNull;

  // Quels périmètres proposer pour un rôle : fermes si le rôle touche Pesées / Rapport,
  // usines s'il touche l'Usine.
  (bool, bool) _scopeKinds(AccessRole? role) {
    if (role == null) return (!_acc.isUsine, _acc.isUsine);
    final scopes = widget.catalog.appsFor(role.permissions).map((a) => a.scope).toSet();
    if (scopes.isEmpty) return (true, true);
    return (scopes.contains('farm'), scopes.contains('usine'));
  }

  /// Ce qui manque au périmètre pour ces permissions (null = complet) : une permission de
  /// ferme (pesées, rapport) exige des fermes, une permission d'usine des usines — on ne
  /// pèse pas « nulle part ». Même règle que le serveur.
  String? _missingPlaces(Iterable<String> keys, AccessScope scope) {
    if (scope.all) return null;
    final kinds = widget.catalog.appsFor(keys).map((a) => a.scope).toSet();
    final needFarm = kinds.contains('farm') && scope.farmIds.isEmpty;
    final needUsine = kinds.contains('usine') && scope.usineIds.isEmpty;
    if (needFarm && needUsine) return 'Choisissez au moins une ferme et une usine';
    if (needFarm) return 'Choisissez au moins une ferme (pesées, rapport journalier…)';
    if (needUsine) return 'Choisissez au moins une usine';
    return null;
  }

  Widget _missingText(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      children: [
        const Icon(Icons.error_outline_rounded, size: 18, color: AccessColors.revokeFg),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(color: AccessColors.revokeFg, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );

  // --- Affectations --------------------------------------------------------------------------
  Future<void> _editAssignment({RoleAssignment? existing}) async {
    final assigned = _assignments.map((a) => a.roleId).toSet();
    final available = widget.roles.where((r) => existing != null || !assigned.contains(r.id)).toList();
    if (available.isEmpty) {
      accessSnack(context, 'Tous les rôles sont déjà affectés à ce compte');
      return;
    }
    String? roleId = existing?.roleId;
    var scope =
        existing?.scope ?? AccessScope(farmIds: !_acc.isUsine && _acc.farmId != null ? [_acc.farmId!] : const []);

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final role = roleId == null ? null : _role(roleId!);
          final (showFarms, showUsines) = _scopeKinds(role);
          final missing = role == null ? null : _missingPlaces(role.permissions, scope);
          return Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    existing == null ? 'Affecter un rôle' : 'Périmètre · ${role?.name ?? ''}',
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 16),
                  if (existing == null) ...[
                    DropdownButtonFormField<String>(
                      initialValue: roleId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Rôle', border: OutlineInputBorder()),
                      items: available
                          .map(
                            (r) => DropdownMenuItem(
                              value: r.id,
                              child: Text(r.name, overflow: TextOverflow.ellipsis),
                            ),
                          )
                          .toList(),
                      onChanged: (v) => setSheet(() => roleId = v),
                    ),
                    const SizedBox(height: 12),
                  ],
                  const Text('Sur quel périmètre ?', style: TextStyle(fontWeight: FontWeight.w700)),
                  if (existing != null && existing.isLegacy)
                    Padding(
                      padding: const EdgeInsets.only(top: 6, bottom: 4),
                      child: AccessInfoBanner(
                        text: _acc.isUsine
                            ? "Les usines choisies sont aussi enregistrées dans les affectations de postes de l'app usine."
                            : role?.systemKey == 'legacy:user'
                            ? "Une seule ferme : elle devient la ferme du compte (écran Utilisateurs). "
                                  "Plusieurs fermes : l'affectation est alors gérée par la console."
                            : "Le nouveau périmètre est enregistré dans la console.",
                      ),
                    ),
                  AccessScopeEditor(
                    scope: scope,
                    farms: widget.farms,
                    usines: widget.usines,
                    showFarms: showFarms,
                    showUsines: showUsines,
                    onChanged: (s) => setSheet(() => scope = s),
                  ),
                  const SizedBox(height: 16),
                  if (missing != null) _missingText(missing),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: AccessColors.violet,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: roleId == null || missing != null ? null : () => popOnce(ctx, true),
                      child: Text(
                        existing == null ? 'Affecter' : 'Enregistrer',
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (ok != true || roleId == null) return;
    if (existing == null) {
      await _run(() => _api.assign(_acc, roleId!, scope), 'Rôle affecté');
    } else {
      await _run(() => _api.updateScope(existing.id, scope), 'Périmètre mis à jour');
    }
  }

  /// Ce que le retrait change vraiment, selon le rôle (le serveur l'écrit aussi dans
  /// l'ancien système : écran Utilisateurs, affectations de postes usine).
  String _removalEffect(RoleAssignment a) {
    final role = _role(a.roleId);
    final key = role?.systemKey;
    if (a.isLegacy && (key == 'legacy:admin' || key == 'legacy:validateur')) {
      return "${_acc.name} redevient « Utilisateur de ferme » : pesées et rapport de sa ferme, "
          "comme si on changeait son rôle dans l'écran Utilisateurs.";
    }
    if (role?.isPosteMirror == true && _acc.isUsine) {
      return "${_acc.name} n'aura plus ce poste dans aucune usine (affectations usine mises à jour).";
    }
    return '${_acc.name} perdra les permissions de ce rôle.';
  }

  Future<void> _removeAssignment(RoleAssignment a) async {
    final name = _role(a.roleId)?.name ?? 'ce rôle';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Retirer « $name » ?'),
        content: Text(_removalEffect(a)),
        actions: [
          TextButton(onPressed: () => popOnce(ctx, false), child: const Text('Annuler')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AccessColors.revokeFg),
            onPressed: () => popOnce(ctx, true),
            child: const Text('Retirer'),
          ),
        ],
      ),
    );
    if (ok == true) await _run(() => _api.unassign(a.id), 'Rôle retiré');
  }

  // --- Exceptions ----------------------------------------------------------------------------
  Future<void> _addOverride() async {
    final existing = _overrides.map((o) => o.key).toSet();
    String? key;
    var grant = true; // le cas courant : donner une permission en plus
    var oScope = AccessScope(farmIds: !_acc.isUsine && _acc.farmId != null ? [_acc.farmId!] : const []);
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          // Accorder une permission de ferme / d'usine : il faut dire OÙ.
          final placeKind = key == null ? null : widget.catalog.app(key!.split('.').first)?.scope;
          final needsPlace = grant && (placeKind == 'farm' || placeKind == 'usine');
          final missing = needsPlace ? _missingPlaces([key!], oScope) : null;
          return SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.85,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Exception pour ce compte',
                        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
                      ),
                      const SizedBox(height: 12),
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(
                            value: true,
                            label: Text('+ Accorder'),
                            icon: Icon(Icons.check_circle_outline_rounded),
                          ),
                          ButtonSegment(value: false, label: Text('− Retirer'), icon: Icon(Icons.block_rounded)),
                        ],
                        selected: {grant},
                        onSelectionChanged: (s) => setSheet(() => grant = s.first),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        grant
                            ? '${_acc.name} AURA cette permission, même si ses rôles ne la donnent pas.'
                            : '${_acc.name} N\'AURA PLUS cette permission, même si un de ses rôles la donne.',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: grant ? AccessColors.grantFg : AccessColors.revokeFg,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: RadioGroup<String>(
                    groupValue: key,
                    onChanged: (v) => setSheet(() => key = v),
                    child: ListView(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      children: [
                        for (final app in widget.catalog.apps) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(8, 12, 8, 4),
                            child: Text(
                              app.label.toUpperCase(),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                letterSpacing: .5,
                                color: AccessColors.app(app.id).ink,
                              ),
                            ),
                          ),
                          ...widget.catalog
                              .permsOf(app.id)
                              .where((p) => !existing.contains(p.key))
                              .map(
                                (p) => RadioListTile<String>(
                                  value: p.key,
                                  activeColor: AccessColors.violet,
                                  dense: true,
                                  title: Text(p.label),
                                ),
                              ),
                        ],
                      ],
                    ),
                  ),
                ),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (needsPlace)
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxHeight: 220),
                            child: SingleChildScrollView(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    placeKind == 'farm' ? 'Sur quelle(s) ferme(s) ?' : 'Sur quelle(s) usine(s) ?',
                                    style: const TextStyle(fontWeight: FontWeight.w700),
                                  ),
                                  AccessScopeEditor(
                                    scope: oScope,
                                    farms: widget.farms,
                                    usines: widget.usines,
                                    showFarms: placeKind == 'farm',
                                    showUsines: placeKind == 'usine',
                                    onChanged: (v) => setSheet(() => oScope = v),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        if (missing != null) _missingText(missing),
                        SizedBox(
                          width: double.infinity,
                          height: 52,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: AccessColors.violet,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                            ),
                            onPressed: key == null || missing != null ? null : () => popOnce(ctx, true),
                            child: Text(
                              grant ? 'Accorder cette permission' : 'Retirer cette permission',
                              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (ok != true || key == null || !mounted) return;
    final label = widget.catalog.permissions.where((p) => p.key == key).firstOrNull?.label ?? key!;
    final sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(grant ? 'Accorder cette permission ?' : 'Retirer cette permission ?'),
        content: Text(
          grant
              ? 'Êtes-vous sûr de vouloir ACCORDER à ${_acc.name} : « $label » ?'
              : 'Êtes-vous sûr de vouloir RETIRER à ${_acc.name} : « $label » ?\n\n'
                    'Il ne l\'aura plus, même si un de ses rôles la donne.',
        ),
        actions: [
          TextButton(onPressed: () => popOnce(ctx, false), child: const Text('Annuler')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: grant ? AccessColors.violet : AccessColors.revokeFg),
            onPressed: () => popOnce(ctx, true),
            child: Text(grant ? 'Oui, accorder' : 'Oui, retirer'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    {
      final placeKind = widget.catalog.app(key!.split('.').first)?.scope;
      final withScope = grant && (placeKind == 'farm' || placeKind == 'usine');
      await _run(() => _api.setOverride(_acc, key!, grant, scope: withScope ? oScope : null), 'Exception ajoutée');
    }
  }

  // --- Rendu ---------------------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AccessColors.surface,
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        foregroundColor: AccessColors.ink,
        title: const Text('Compte', style: TextStyle(fontSize: 15, color: AccessColors.muted)),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator(color: AccessColors.violet))
          : _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_error!, textAlign: TextAlign.center),
              ),
            )
          : RefreshIndicator(
              color: AccessColors.violet,
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.only(bottom: 32),
                children: [
                  _header(),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        _modulesCard(),
                        const SizedBox(height: 14),
                        _assignmentsCard(),
                        const SizedBox(height: 14),
                        _overridesCard(),
                        const SizedBox(height: 14),
                        _effectiveCard(),
                      ],
                    ),
                  ),
                ],
              ),
            ),
      // En bas, à portée du pouce : désactiver / réactiver, supprimer.
      bottomNavigationBar: _loading
          ? null
          : SafeArea(
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(top: BorderSide(color: Color(0xFFE6E8E3))),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          foregroundColor: _active ? AccessColors.ink : AccessColors.violetDark,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: _toggleActive,
                        icon: Icon(_active ? Icons.block_rounded : Icons.check_circle_outline_rounded),
                        label: Text(
                          _active ? 'Désactiver' : 'Réactiver',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(48),
                          backgroundColor: AccessColors.revokeFg,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: _deleteAccount,
                        icon: const Icon(Icons.delete_outline_rounded),
                        label: const Text('Supprimer', style: TextStyle(fontWeight: FontWeight.w800)),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }

  Widget _header() => Container(
    color: Colors.white,
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
    child: Row(
      children: [
        AccessInitials(
          text: _acc.name,
          round: true,
          size: 56,
          background: _acc.isUsine ? AccessColors.app('usine').tint : AccessColors.violetTint,
          foreground: _acc.isUsine ? AccessColors.app('usine').ink : AccessColors.violetDark,
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_acc.name, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.w800)),
              const SizedBox(height: 2),
              Text(
                [
                  _acc.isUsine ? 'Compte usine' : 'Compte ferme',
                  if (_acc.legacyRole != null) 'ancien rôle : ${_acc.legacyRole}',
                ].join(' · '),
                style: const TextStyle(fontSize: 13, color: AccessColors.muted),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: _active ? AccessColors.violetTint : const Color(0xFFF0F2EF),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            _active ? 'Actif' : 'Désactivé',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: _active ? AccessColors.violetDark : AccessColors.muted,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _sectionTitle(String title, {String? subtitle, VoidCallback? onAdd}) => Padding(
    padding: const EdgeInsets.only(bottom: 10),
    child: Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800)),
              if (subtitle != null) Text(subtitle, style: const TextStyle(fontSize: 12, color: AccessColors.muted)),
            ],
          ),
        ),
        if (onAdd != null)
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AccessColors.violet, minimumSize: const Size(44, 44)),
            onPressed: onAdd,
            child: const Text('+ Ajouter', style: TextStyle(fontWeight: FontWeight.w700)),
          ),
      ],
    ),
  );

  Widget _modulesCard() {
    final mods = _effective!.modules.toSet();
    return AccessCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('À la connexion, il voit', subtitle: 'calculé à partir de ses permissions'),
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            childAspectRatio: 2.6,
            children: widget.catalog.apps.map((a) {
              final p = AccessColors.app(a.id);
              final on = mods.contains(a.id);
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: on ? p.tint : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                  border: on ? null : Border.all(color: AccessColors.switchOff, width: 1.5),
                ),
                child: Row(
                  children: [
                    Icon(p.icon, size: 20, color: on ? p.ink : AccessColors.muted),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        on ? a.label : '${a.label} · non',
                        maxLines: 2,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: on ? FontWeight.w800 : FontWeight.w500,
                          color: on ? p.ink : AccessColors.muted,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _assignmentsCard() => AccessCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle('Affectations', subtitle: 'un rôle, sur un périmètre', onAdd: () => _editAssignment()),
        if (_assignments.isEmpty)
          const Text(
            'Aucun rôle : ce compte n\'a accès à rien dans le nouveau système.',
            style: TextStyle(color: AccessColors.revokeFg, fontSize: 13),
          ),
        ..._assignments.map((a) {
          final role = _role(a.roleId);
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(
              border: Border.all(color: const Color(0xFFE6EAE6)),
              borderRadius: BorderRadius.circular(12),
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () => _editAssignment(existing: a),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 0, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            role?.name ?? 'Rôle supprimé',
                            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                          ),
                        ),
                        // AUTO = repris de l'app ; modifiable quand même (écrit dans l'ancien système).
                        if (a.isLegacy) const AccessAutoBadge(),
                        IconButton(
                          tooltip: 'Retirer ${role?.name ?? 'ce rôle'}',
                          icon: const Icon(Icons.close_rounded, color: AccessColors.muted, size: 20),
                          onPressed: () => _removeAssignment(a),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF0F2EF),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            accessScopeLabel(a.scope, widget.farms, widget.usines),
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                    if (role != null && _missingPlaces(role.permissions, a.scope) != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 8, right: 12),
                        child: Text(
                          '${_missingPlaces(role.permissions, a.scope)} : sans ça, ce rôle ne donne accès à rien. '
                          'Touchez pour compléter.',
                          style: const TextStyle(
                            fontSize: 12,
                            color: AccessColors.revokeFg,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        }),
      ],
    ),
  );

  Widget _overridesCard() => AccessCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _sectionTitle(
          'Exceptions pour ce compte',
          subtitle: 'priment sur les rôles · à garder rares',
          onAdd: _addOverride,
        ),
        if (_overrides.isEmpty) const Text('Aucune', style: TextStyle(color: AccessColors.muted, fontSize: 13)),
        ..._overrides.map((o) {
          final def = widget.catalog.byKey(o.key);
          final app = widget.catalog.app(o.key.split('.').first);
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.fromLTRB(12, 6, 0, 6),
            decoration: BoxDecoration(
              color: o.grant ? AccessColors.grantBg : AccessColors.revokeBg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 13,
                  backgroundColor: o.grant ? AccessColors.grantFg : AccessColors.revokeFg,
                  child: Text(
                    o.grant ? '+' : '−',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(def?.label ?? o.key, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700)),
                      Text(
                        "${o.grant ? 'accordé' : 'retiré'} · ${app?.label ?? ''}"
                        "${o.grant && o.scope != null ? ' · ${accessScopeLabel(o.scope!, widget.farms, widget.usines)}' : ''}"
                        "${o.isLegacy ? " · repris de l'écran Utilisateurs" : ''}",
                        style: const TextStyle(fontSize: 12, color: AccessColors.muted),
                      ),
                    ],
                  ),
                ),
                if (o.isLegacy) const AccessAutoBadge(),
                IconButton(
                  tooltip: "Supprimer l'exception",
                  icon: const Icon(Icons.close_rounded, size: 20, color: AccessColors.muted),
                  onPressed: () => _run(() => _api.deleteOverride(o.id), 'Exception supprimée'),
                ),
              ],
            ),
          );
        }),
      ],
    ),
  );

  Widget _effectiveCard() {
    final perms = _effective!.permissions;
    return AccessCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('Permissions effectives'),
          if (perms.isEmpty)
            const Text('Aucune permission.', style: TextStyle(color: AccessColors.muted, fontSize: 13)),
          for (final app in widget.catalog.apps)
            if (perms.any((p) => p.key.startsWith('${app.id}.'))) ...[
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 6),
                child: Text(
                  '${app.label.toUpperCase()} · ${perms.where((p) => p.key.startsWith('${app.id}.')).length}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: .5,
                    color: AccessColors.app(app.id).ink,
                  ),
                ),
              ),
              ...perms
                  .where((p) => p.key.startsWith('${app.id}.'))
                  .map(
                    (p) => Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Icon(Icons.check_rounded, size: 16, color: AccessColors.app(app.id).color),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text.rich(
                              TextSpan(
                                children: [
                                  TextSpan(
                                    text: widget.catalog.byKey(p.key)?.label ?? p.key,
                                    style: const TextStyle(fontSize: 13),
                                  ),
                                  if (app.scope != 'global')
                                    TextSpan(
                                      text:
                                          '  ${accessScopeLabel(AccessScope(all: p.all, farmIds: p.farmIds, usineIds: p.usineIds), widget.farms, widget.usines)}',
                                      style: const TextStyle(fontSize: 12, color: AccessColors.muted),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
            ],
        ],
      ),
    );
  }
}
