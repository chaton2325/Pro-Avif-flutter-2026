import 'package:flutter/material.dart';
import '../models/access.dart';
import '../models/farm.dart';
import '../models/usine.dart';
import '../services/access_service.dart';
import '../utils/access_colors.dart';
import '../widgets/access_widgets.dart';
import '../widgets/blocking_loader.dart';

/// Nouveau compte depuis Accès & permissions : nom, mot de passe et rôle(s) en une fois.
/// Le compte n'a QUE les rôles choisis (pas le rôle « Utilisateur de ferme » d'office).
/// Après confirmation, les identifiants à transmettre sont affichés. Renvoie le compte créé.
Future<AccessAccount?> showAccessNewAccountSheet(
  BuildContext context, {
  required AccessCatalog catalog,
  required List<AccessRole> roles,
  required List<Farm> farms,
  required List<Usine> usines,
  String? roleId,
}) async {
  final form = await showModalBottomSheet<_NewAccount>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: Colors.white,
    builder: (_) => _NewAccountSheet(catalog: catalog, roles: roles, farms: farms, usines: usines, roleId: roleId),
  );
  if (form == null || !context.mounted) return null;

  final roleNames = [
    for (final r in roles)
      if (form.roleIds.contains(r.id)) r.name,
  ];
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Créer ce compte ?'),
      content: Text(
        'Êtes-vous sûr de vouloir créer le compte « ${form.name} » '
        'avec ${roleNames.length > 1 ? 'les rôles' : 'le rôle'} ${roleNames.join(', ')} ?\n\n'
        'Il ne verra que ce que ${roleNames.length > 1 ? 'ces rôles permettent' : 'ce rôle permet'}.',
      ),
      actions: [
        TextButton(onPressed: () => popOnce(ctx, false), child: const Text('Annuler')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AccessColors.violet),
          onPressed: () => popOnce(ctx, true),
          child: const Text('Oui, créer'),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return null;

  try {
    final account = await runBlocking(
      context,
      () => AccessService.instance.createAccount(
        name: form.name,
        password: form.password,
        roleIds: form.roleIds.toList(),
        scope: form.scope,
      ),
    );
    if (!context.mounted) return account;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Compte créé'),
        content: SelectableText(
          'Identifiants à transmettre :\n\n'
          'Nom : ${form.name}\n'
          'Mot de passe : ${form.password}\n\n'
          'Rôle${roleNames.length > 1 ? 's' : ''} : ${roleNames.join(', ')}',
          style: const TextStyle(height: 1.45),
        ),
        actions: [
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AccessColors.violet),
            onPressed: () => popOnce(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    return account;
  } catch (e) {
    if (context.mounted) accessSnack(context, e.toString(), error: true);
    return null;
  }
}

class _NewAccount {
  final String name;
  final String password;
  final Set<String> roleIds;
  final AccessScope scope;

  const _NewAccount(this.name, this.password, this.roleIds, this.scope);
}

class _NewAccountSheet extends StatefulWidget {
  final AccessCatalog catalog;
  final List<AccessRole> roles;
  final List<Farm> farms;
  final List<Usine> usines;
  final String? roleId;

  const _NewAccountSheet({
    required this.catalog,
    required this.roles,
    required this.farms,
    required this.usines,
    this.roleId,
  });

  @override
  State<_NewAccountSheet> createState() => _NewAccountSheetState();
}

class _NewAccountSheetState extends State<_NewAccountSheet> {
  final _name = TextEditingController();
  final _password = TextEditingController();
  late final Set<String> _roleIds = {?widget.roleId};
  AccessScope _scope = const AccessScope();
  bool _show = true;
  String? _error;

  /// Rôles proposés : actifs, sauf l'administrateur général (créé depuis l'écran Utilisateurs).
  List<AccessRole> get _choices =>
      widget.roles.where((r) => r.id != null && r.isActive && r.systemKey != 'legacy:admin').toList()
        ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  Set<String> get _kinds {
    final keys = [
      for (final r in widget.roles)
        if (_roleIds.contains(r.id)) ...r.permissions,
    ];
    return widget.catalog.appsFor(keys).map((a) => a.scope).toSet();
  }

  @override
  void dispose() {
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  void _ok() {
    final name = _name.text.trim();
    final password = _password.text.trim();
    final kinds = _kinds;
    String? err;
    if (name.isEmpty) {
      err = 'Le nom est obligatoire';
    } else if (password.length < 4) {
      err = 'Mot de passe : au moins 4 caractères';
    } else if (_roleIds.isEmpty) {
      err = 'Choisissez au moins un rôle';
    } else if (!_scope.all && kinds.contains('farm') && _scope.farmIds.isEmpty) {
      err = 'Choisissez au moins une ferme (ou « Toutes »)';
    } else if (!_scope.all && kinds.contains('usine') && _scope.usineIds.isEmpty) {
      err = 'Choisissez au moins une usine (ou « Toutes »)';
    }
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    popOnce(context, _NewAccount(name, password, {..._roleIds}, _scope));
  }

  @override
  Widget build(BuildContext context) {
    final kinds = _kinds;
    final needPlaces = kinds.contains('farm') || kinds.contains('usine');
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('Nouveau compte', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
            const Text(
              'Il n\'aura que les rôles choisis ici.',
              style: TextStyle(fontSize: 12.5, color: AccessColors.muted),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(labelText: 'Nom (pour se connecter)', border: OutlineInputBorder()),
              onChanged: (_) => setState(() => _error = null),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              obscureText: !_show,
              decoration: InputDecoration(
                labelText: 'Mot de passe',
                helperText: 'Au moins 4 caractères',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  tooltip: _show ? 'Masquer' : 'Afficher',
                  icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                  onPressed: () => setState(() => _show = !_show),
                ),
              ),
              onChanged: (_) => setState(() => _error = null),
            ),
            const SizedBox(height: 16),
            const Text('Rôle(s)', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final r in _choices)
                  FilterChip(
                    label: Text(r.name),
                    selected: _roleIds.contains(r.id),
                    selectedColor: AccessColors.violetTint,
                    checkmarkColor: AccessColors.violetDark,
                    side: BorderSide(color: _roleIds.contains(r.id) ? AccessColors.violet : AccessColors.border),
                    onSelected: (v) => setState(() {
                      v ? _roleIds.add(r.id!) : _roleIds.remove(r.id);
                      _error = null;
                    }),
                  ),
              ],
            ),
            if (needPlaces) ...[
              const SizedBox(height: 16),
              const Text('Sur quel périmètre ?', style: TextStyle(fontWeight: FontWeight.w700)),
              AccessScopeEditor(
                scope: _scope,
                farms: widget.farms,
                usines: widget.usines,
                showFarms: kinds.contains('farm'),
                showUsines: kinds.contains('usine'),
                onChanged: (s) => setState(() {
                  _scope = s;
                  _error = null;
                }),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!, style: const TextStyle(color: AccessColors.revokeFg)),
            ],
            const SizedBox(height: 16),
            SizedBox(
              height: 52,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: AccessColors.violet,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                ),
                onPressed: _ok,
                child: const Text('Créer le compte', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
