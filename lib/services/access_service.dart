import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/access.dart';
import '../models/farm.dart';
import 'mongo_service.dart';

/// Erreur renvoyée par l'API du module Accès, avec le message lisible du serveur.
class AccessException implements Exception {
  final String message;
  AccessException(this.message);
  @override
  String toString() => message;
}

/// Appels du module « Accès & permissions » (routes /access/* du backend). Séparé de
/// MongoService pour garder ce module autonome ; réutilise sa baseUrl et le compte connecté
/// (envoyé en X-Actor pour le journal d'audit).
class AccessService {
  AccessService._();
  static final AccessService instance = AccessService._();

  String get _base => '${MongoService().baseUrl}/access';

  Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    'X-Actor': MongoService().currentUser?.name ?? 'admin',
  };

  dynamic _decode(http.Response r) {
    final body = r.body.isEmpty ? null : jsonDecode(utf8.decode(r.bodyBytes));
    if (r.statusCode >= 200 && r.statusCode < 300) return body;
    var msg = 'Erreur ${r.statusCode}';
    if (body is Map && body['detail'] != null) {
      final d = body['detail'];
      if (d is String) {
        msg = d;
      } else if (d is List && d.isNotEmpty && d.first is Map) {
        msg = (d.first['msg'] ?? msg).toString().replaceFirst('Value error, ', '');
      }
    }
    throw AccessException(msg);
  }

  Future<dynamic> _get(String path) async => _decode(await http.get(Uri.parse('$_base$path'), headers: _headers));
  Future<dynamic> _post(String path, Object body) async =>
      _decode(await http.post(Uri.parse('$_base$path'), headers: _headers, body: jsonEncode(body)));
  Future<dynamic> _put(String path, Object body) async =>
      _decode(await http.put(Uri.parse('$_base$path'), headers: _headers, body: jsonEncode(body)));
  Future<dynamic> _delete(String path) async => _decode(await http.delete(Uri.parse('$_base$path'), headers: _headers));
  Future<dynamic> _patch(String path, Object body) async =>
      _decode(await http.patch(Uri.parse('$_base$path'), headers: _headers, body: jsonEncode(body)));

  /// Désactiver (connexion bloquée, tout est gardé) ou réactiver un compte.
  Future<void> setAccountActive(AccessAccount a, bool active) async =>
      _patch('/accounts/${a.accountType}/${a.id}/active', {'active': active});

  /// Supprimer un compte (avec ses rôles et exceptions ; ses saisies restent).
  Future<void> deleteAccount(AccessAccount a) async => _delete('/accounts/${a.accountType}/${a.id}');

  // --- Catalogue & rôles ---
  Future<AccessCatalog> catalog() async => AccessCatalog.fromMap(Map<String, dynamic>.from(await _get('/catalog')));

  Future<List<AccessRole>> roles() async =>
      (await _get('/roles') as List).map((r) => AccessRole.fromMap(Map<String, dynamic>.from(r))).toList();

  Future<AccessRole> saveRole(AccessRole role) async {
    final data = role.id == null
        ? await _post('/roles', role.toJson())
        : await _put('/roles/${role.id}', role.toJson());
    return AccessRole.fromMap(Map<String, dynamic>.from(data));
  }

  Future<void> deleteRole(String id) async => _delete('/roles/$id');

  /// Comptes qui ont ce rôle aujourd'hui.
  Future<List<RoleMember>> roleMembers(String roleId) async => (await _get('/roles/$roleId/members') as List)
      .map((m) => RoleMember.fromMap(Map<String, dynamic>.from(m)))
      .toList();

  /// Historique des comptes du rôle, du plus récent au plus ancien : (total, page).
  Future<(int, List<RoleHistoryEntry>)> roleHistory(String roleId, {int skip = 0, int limit = 30}) async {
    final data = Map<String, dynamic>.from(await _get('/roles/$roleId/history?skip=$skip&limit=$limit'));
    return (
      (data['total'] as num?)?.toInt() ?? 0,
      (data['items'] as List).map((h) => RoleHistoryEntry.fromMap(Map<String, dynamic>.from(h))).toList(),
    );
  }

  // --- Comptes ---
  Future<List<AccessAccount>> accounts() async =>
      (await _get('/accounts') as List).map((a) => AccessAccount.fromMap(Map<String, dynamic>.from(a))).toList();

  /// Nouveau compte avec ses rôles (il n'a que ceux-là).
  Future<AccessAccount> createAccount({
    required String name,
    required String password,
    required List<String> roleIds,
    AccessScope scope = const AccessScope(),
  }) async => AccessAccount.fromMap(
    Map<String, dynamic>.from(
      await _post('/accounts', {'name': name, 'password': password, 'roleIds': roleIds, 'scope': scope.toJson()}),
    ),
  );

  Future<EffectiveAccess> effective(AccessAccount account) async =>
      EffectiveAccess.fromMap(Map<String, dynamic>.from(await _get('/effective/${account.accountType}/${account.id}')));

  // --- Affectations ---
  Future<List<RoleAssignment>> assignments({String? accountId}) async {
    final q = accountId == null ? '' : '?accountId=$accountId';
    return (await _get('/assignments$q') as List)
        .map((a) => RoleAssignment.fromMap(Map<String, dynamic>.from(a)))
        .toList();
  }

  Future<void> assign(AccessAccount account, String roleId, AccessScope scope) async => _post('/assignments', {
    'accountId': account.id,
    'accountType': account.accountType,
    'roleId': roleId,
    'scope': scope.toJson(),
  });

  Future<void> updateScope(String assignmentId, AccessScope scope) async =>
      _put('/assignments/$assignmentId', {'scope': scope.toJson()});

  Future<void> unassign(String assignmentId) async => _delete('/assignments/$assignmentId');

  // --- Exceptions individuelles ---
  Future<List<PermissionOverride>> overrides(String accountId) async =>
      (await _get('/overrides?accountId=$accountId') as List)
          .map((o) => PermissionOverride.fromMap(Map<String, dynamic>.from(o)))
          .toList();

  /// [scope] : obligatoire pour ACCORDER une permission de ferme ou d'usine (où elle vaut).
  Future<void> setOverride(AccessAccount account, String key, bool grant, {AccessScope? scope}) async =>
      _put('/overrides', {
        'accountId': account.id,
        'accountType': account.accountType,
        'key': key,
        'grant': grant,
        if (scope != null) 'scope': scope.toJson(),
      });

  Future<void> deleteOverride(String id) async => _delete('/overrides/$id');

  // --- Fermes & salles (création et ajout uniquement : les données sont liées aux noms) ---
  Future<Farm> createFarm(String name, List<String> rooms, bool isProduction) async => Farm.fromMap(
    Map<String, dynamic>.from(await _post('/farms', {'name': name, 'rooms': rooms, 'isProduction': isProduction})),
  );

  Future<Farm> addRoom(String farmId, String room) async =>
      Farm.fromMap(Map<String, dynamic>.from(await _post('/farms/$farmId/rooms', {'name': room})));
}
