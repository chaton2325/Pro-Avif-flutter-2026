// Module « Accès & permissions » : modèles côté client. Le catalogue (applications et
// permissions) vient toujours du serveur (GET /access/catalog) — jamais de copie locale.

class AccessApp {
  final String id;
  final String label;
  final String scope; // 'farm' | 'usine' | 'global'

  const AccessApp({required this.id, required this.label, required this.scope});

  factory AccessApp.fromMap(Map<String, dynamic> m) =>
      AccessApp(id: m['id'] as String, label: m['label'] as String, scope: m['scope'] as String);
}

class PermissionDef {
  final String key;
  final String label;
  final bool sensitive;
  final String app;

  const PermissionDef({required this.key, required this.label, required this.sensitive, required this.app});

  factory PermissionDef.fromMap(Map<String, dynamic> m) => PermissionDef(
    key: m['key'] as String,
    label: m['label'] as String,
    sensitive: m['sensitive'] == true,
    app: m['app'] as String,
  );
}

class AccessCatalog {
  final List<AccessApp> apps;
  final List<PermissionDef> permissions;

  AccessCatalog({required this.apps, required this.permissions});

  factory AccessCatalog.fromMap(Map<String, dynamic> m) => AccessCatalog(
    apps: (m['apps'] as List).map((a) => AccessApp.fromMap(Map<String, dynamic>.from(a))).toList(),
    permissions: (m['permissions'] as List).map((p) => PermissionDef.fromMap(Map<String, dynamic>.from(p))).toList(),
  );

  List<PermissionDef> permsOf(String appId) => permissions.where((p) => p.app == appId).toList();

  PermissionDef? byKey(String key) {
    for (final p in permissions) {
      if (p.key == key) return p;
    }
    return null;
  }

  AccessApp? app(String id) {
    for (final a in apps) {
      if (a.id == id) return a;
    }
    return null;
  }

  /// Applications touchées par un ensemble de clés, dans l'ordre du catalogue.
  List<AccessApp> appsFor(Iterable<String> keys) {
    final ids = keys.map((k) => k.split('.').first).toSet();
    return apps.where((a) => ids.contains(a.id)).toList();
  }
}

class AccessRole {
  final String? id;
  final String name;
  final String description;
  final Set<String> permissions;
  final bool isActive;
  final int accountsCount;
  // Rôle repris automatiquement de l'application (voir access_sync.py côté serveur) :
  // 'legacy:admin' | 'legacy:user' | 'legacy:validateur' | 'poste:<id>'. Null = créé ici.
  final String? systemKey;

  AccessRole({
    this.id,
    required this.name,
    this.description = '',
    Set<String>? permissions,
    this.isActive = true,
    this.accountsCount = 0,
    this.systemKey,
  }) : permissions = permissions ?? <String>{};

  bool get isSystem => systemKey != null;
  bool get isPosteMirror => systemKey?.startsWith('poste:') ?? false;
  bool get isSuperAdmin => systemKey == 'legacy:admin';

  factory AccessRole.fromMap(Map<String, dynamic> m) => AccessRole(
    id: m['_id'] as String?,
    name: m['name'] as String,
    description: m['description'] as String? ?? '',
    permissions: Set<String>.from(m['permissions'] ?? const []),
    isActive: m['isActive'] != false,
    accountsCount: (m['accountsCount'] as num?)?.toInt() ?? 0,
    systemKey: m['systemKey'] as String?,
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'description': description,
    'permissions': permissions.toList()..sort(),
    'isActive': isActive,
  };
}

class AccessScope {
  final bool all;
  final List<String> farmIds;
  final List<String> usineIds;

  const AccessScope({this.all = false, this.farmIds = const [], this.usineIds = const []});

  factory AccessScope.fromMap(Map<String, dynamic>? m) => AccessScope(
    all: m?['all'] == true,
    farmIds: List<String>.from(m?['farmIds'] ?? const []),
    usineIds: List<String>.from(m?['usineIds'] ?? const []),
  );

  Map<String, dynamic> toJson() => {'all': all, 'farmIds': farmIds, 'usineIds': usineIds};

  bool get isEmpty => !all && farmIds.isEmpty && usineIds.isEmpty;
}

class RoleAssignment {
  final String id;
  final String accountId;
  final String accountType;
  final String roleId;
  final AccessScope scope;
  final bool isLegacy; // repris de l'application : se gère depuis l'ancien écran

  RoleAssignment({
    required this.id,
    required this.accountId,
    required this.accountType,
    required this.roleId,
    required this.scope,
    this.isLegacy = false,
  });

  factory RoleAssignment.fromMap(Map<String, dynamic> m) => RoleAssignment(
    id: m['_id'] as String,
    accountId: m['accountId'] as String,
    accountType: m['accountType'] as String,
    roleId: m['roleId'] as String,
    scope: AccessScope.fromMap(m['scope'] == null ? null : Map<String, dynamic>.from(m['scope'])),
    isLegacy: m['source'] == 'legacy',
  );
}

class PermissionOverride {
  final String id;
  final String key;
  final bool grant;
  final bool isLegacy;
  final AccessScope? scope; // fermes / usines où une permission accordée vaut

  PermissionOverride({required this.id, required this.key, required this.grant, this.isLegacy = false, this.scope});

  factory PermissionOverride.fromMap(Map<String, dynamic> m) => PermissionOverride(
    id: m['_id'] as String,
    key: m['key'] as String,
    grant: m['grant'] == true,
    isLegacy: m['source'] == 'legacy',
    scope: m['scope'] is Map ? AccessScope.fromMap(Map<String, dynamic>.from(m['scope'])) : null,
  );
}

class AccessAccount {
  final String id;
  final String name;
  final String accountType; // 'user' (fermes) | 'usine_user'
  final bool isActive;
  final String? legacyRole;
  final String? farmId;
  final int assignmentsCount;
  final int overridesCount;

  AccessAccount({
    required this.id,
    required this.name,
    required this.accountType,
    required this.isActive,
    this.legacyRole,
    this.farmId,
    this.assignmentsCount = 0,
    this.overridesCount = 0,
  });

  factory AccessAccount.fromMap(Map<String, dynamic> m) => AccessAccount(
    id: m['id'] as String,
    name: m['name'] as String,
    accountType: m['accountType'] as String,
    isActive: m['isActive'] != false,
    legacyRole: m['legacyRole'] as String?,
    farmId: m['farmId'] as String?,
    assignmentsCount: (m['assignmentsCount'] as num?)?.toInt() ?? 0,
    overridesCount: (m['overridesCount'] as num?)?.toInt() ?? 0,
  );

  bool get isUsine => accountType == 'usine_user';
}

class EffectivePermission {
  final String key;
  final bool all;
  final List<String> farmIds;
  final List<String> usineIds;

  EffectivePermission({required this.key, required this.all, required this.farmIds, required this.usineIds});

  factory EffectivePermission.fromMap(Map<String, dynamic> m) => EffectivePermission(
    key: m['key'] as String,
    all: m['all'] == true,
    farmIds: List<String>.from(m['farmIds'] ?? const []),
    usineIds: List<String>.from(m['usineIds'] ?? const []),
  );
}

class EffectiveAccess {
  final List<EffectivePermission> permissions;
  final List<String> modules;

  /// Bâtiments auxquels le compte est rattaché (sa ferme + les fermes du périmètre de ses
  /// rôles). Vide = rattaché à aucun bâtiment.
  final List<String> farmIds;

  EffectiveAccess({required this.permissions, required this.modules, this.farmIds = const []});

  factory EffectiveAccess.fromMap(Map<String, dynamic> m) => EffectiveAccess(
    permissions: (m['permissions'] as List)
        .map((p) => EffectivePermission.fromMap(Map<String, dynamic>.from(p)))
        .toList(),
    modules: List<String>.from(m['modules'] ?? const []),
    farmIds: List<String>.from(m['farmIds'] ?? const []),
  );

  /// Vrai si la permission est accordée (sur la ferme / l'usine donnée si précisée).
  bool can(String key, {String? farmId, String? usineId}) {
    for (final p in permissions) {
      if (p.key != key) continue;
      if (p.all) return true;
      if (farmId == null && usineId == null) return true;
      if (farmId != null && p.farmIds.contains(farmId)) return true;
      if (usineId != null && p.usineIds.contains(usineId)) return true;
    }
    return false;
  }
}

/// Date renvoyée par le serveur (UTC sans fuseau) → heure locale.
DateTime? _accessDate(dynamic v) {
  if (v is! String || v.isEmpty) return null;
  final hasTz = v.endsWith('Z') || RegExp(r'[+-]\d\d:\d\d$').hasMatch(v);
  return DateTime.tryParse(hasTz ? v : '${v}Z')?.toLocal();
}

/// Un compte qui a le rôle aujourd'hui (GET /access/roles/{id}/members).
class RoleMember {
  final String assignmentId;
  final String accountId;
  final String accountType;
  final String accountName;
  final bool isActive;
  final bool isLegacy;
  final String scopeLabel;
  final AccessScope scope;
  final DateTime? since;

  RoleMember({
    required this.assignmentId,
    required this.accountId,
    required this.accountType,
    required this.accountName,
    required this.isActive,
    required this.isLegacy,
    required this.scopeLabel,
    this.scope = const AccessScope(),
    this.since,
  });

  bool get isUsine => accountType == 'usine_user';

  factory RoleMember.fromMap(Map<String, dynamic> m) => RoleMember(
    assignmentId: m['assignmentId'] as String,
    accountId: m['accountId'] as String,
    accountType: m['accountType'] as String,
    accountName: m['accountName'] as String? ?? '?',
    isActive: m['isActive'] != false,
    isLegacy: m['source'] == 'legacy',
    scopeLabel: m['scopeLabel'] as String? ?? '',
    scope: AccessScope.fromMap(m['scope'] is Map ? Map<String, dynamic>.from(m['scope']) : null),
    since: _accessDate(m['since']),
  );
}

/// Un mouvement dans l'historique d'un rôle : compte ajouté, retiré ou périmètre changé.
class RoleHistoryEntry {
  final String accountId;
  final String accountType;
  final String accountName;
  final String action; // added | removed | scope
  final String detail;
  final String by;
  final DateTime? at;

  RoleHistoryEntry({
    required this.accountId,
    required this.accountType,
    required this.accountName,
    required this.action,
    required this.detail,
    required this.by,
    this.at,
  });

  factory RoleHistoryEntry.fromMap(Map<String, dynamic> m) => RoleHistoryEntry(
    accountId: m['accountId'] as String? ?? '',
    accountType: m['accountType'] as String? ?? 'user',
    accountName: m['accountName'] as String? ?? '?',
    action: m['action'] as String? ?? '',
    detail: m['detail'] as String? ?? '',
    by: m['by'] as String? ?? '',
    at: _accessDate(m['at']),
  );
}
