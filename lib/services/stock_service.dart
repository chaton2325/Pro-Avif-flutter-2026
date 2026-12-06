import 'dart:convert';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../models/stock.dart';
import 'mongo_service.dart';

/// Erreur renvoyée par l'API du stock, avec le message lisible du serveur.
class StockException implements Exception {
  final String message;
  StockException(this.message);
  @override
  String toString() => message;
}

/// Appels du module « Stock matériel » (routes /stock/* et /files du backend). Envoie le
/// compte connecté en X-Actor : chaque modification garde qui l'a faite.
class StockService {
  StockService._();
  static final StockService instance = StockService._();

  String get _root => MongoService().baseUrl;
  String get _base => '$_root/stock';

  String get _actor => MongoService().currentUser?.name ?? MongoService().currentUsineUser?.name ?? 'app';

  Map<String, String> get _headers => {'Content-Type': 'application/json', 'X-Actor': _actor};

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
    throw StockException(msg);
  }

  Uri _uri(String path, [Map<String, String>? query]) {
    final u = Uri.parse('$_base$path');
    return query == null || query.isEmpty ? u : u.replace(queryParameters: query);
  }

  Future<dynamic> _get(String path, [Map<String, String>? q]) async =>
      _decode(await http.get(_uri(path, q), headers: _headers));
  Future<dynamic> _post(String path, Object body) async =>
      _decode(await http.post(_uri(path), headers: _headers, body: jsonEncode(body)));
  Future<dynamic> _put(String path, Object body) async =>
      _decode(await http.put(_uri(path), headers: _headers, body: jsonEncode(body)));
  Future<dynamic> _patch(String path, Map<String, String> q) async =>
      _decode(await http.patch(_uri(path, q), headers: _headers));

  List<Map<String, dynamic>> _list(dynamic v) => (v as List).map((e) => Map<String, dynamic>.from(e)).toList();

  /// Accueil du module : catégories et chiffres clés.
  Future<StockMeta> meta() async => StockMeta.fromMap(Map<String, dynamic>.from(await _get('/meta')));

  // --- Catégories ----------------------------------------------------------------------
  Future<List<StockCategory>> categories({bool includeInactive = false}) async => _list(
    await _get('/categories', {if (includeInactive) 'includeInactive': 'true'}),
  ).map(StockCategory.fromMap).toList();

  Future<void> saveCategory({
    String? id,
    required String name,
    required String icon,
    required bool requiresFridge,
    required bool perishableDefault,
  }) async {
    final body = {'name': name, 'icon': icon, 'requiresFridge': requiresFridge, 'perishableDefault': perishableDefault};
    id == null ? await _post('/categories', body) : await _put('/categories/$id', body);
  }

  Future<void> setCategoryActive(String id, bool active) => _patch('/categories/$id/active', {'active': '$active'});

  // --- Unités de suivi ----------------------------------------------------------------
  Future<List<StockUnit>> units({bool includeInactive = false}) async =>
      _list(await _get('/units', {if (includeInactive) 'includeInactive': 'true'})).map(StockUnit.fromMap).toList();

  Future<void> saveUnit({String? id, required String name}) async =>
      id == null ? await _post('/units', {'name': name}) : await _put('/units/$id', {'name': name});

  /// Crée une unité et la renvoie (pour la choisir aussitôt dans la fiche article).
  Future<StockUnit> createUnit(String name) async =>
      StockUnit.fromMap(Map<String, dynamic>.from(await _post('/units', {'name': name})));

  Future<void> setUnitActive(String id, bool active) => _patch('/units/$id/active', {'active': '$active'});

  // --- Lieux de stockage ---------------------------------------------------------------
  Future<List<StockLocation>> locations({String? type, bool includeInactive = false}) async => _list(
    await _get('/locations', {if (type != null) 'type': type, if (includeInactive) 'includeInactive': 'true'}),
  ).map(StockLocation.fromMap).toList();

  Future<void> saveLocation({String? id, required Map<String, dynamic> body}) async =>
      id == null ? await _post('/locations', body) : await _put('/locations/$id', body);

  Future<void> setLocationActive(String id, bool active) => _patch('/locations/$id/active', {'active': '$active'});

  // --- Articles ------------------------------------------------------------------------
  Future<List<StockItem>> items({String? categoryId, String? q, bool includeInactive = false}) async => _list(
    await _get('/items', {
      if (categoryId != null) 'categoryId': categoryId,
      if (q != null && q.trim().isNotEmpty) 'q': q.trim(),
      if (includeInactive) 'includeInactive': 'true',
    }),
  ).map(StockItem.fromMap).toList();

  Future<StockItem> saveItem({String? id, required Map<String, dynamic> body}) async => StockItem.fromMap(
    Map<String, dynamic>.from(id == null ? await _post('/items', body) : await _put('/items/$id', body)),
  );

  Future<void> setItemActive(String id, bool active) => _patch('/items/$id/active', {'active': '$active'});

  // --- Photos (module de fichiers du serveur) ------------------------------------------
  /// Envoie une photo d'article ; renvoie son id de fichier.
  Future<String> uploadPhoto(Uint8List bytes, String filename) async {
    final req = http.MultipartRequest('POST', Uri.parse('$_root/files'))
      ..headers['X-Actor'] = _actor
      ..fields['folder'] = 'stock-items'
      ..files.add(http.MultipartFile.fromBytes('file', bytes, filename: filename));
    final res = await http.Response.fromStream(await req.send());
    return (_decode(res) as Map)['id'] as String;
  }

  String photoUrl(String fileId) => '$_root/files/$fileId';
}
