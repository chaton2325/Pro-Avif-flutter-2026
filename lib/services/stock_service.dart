import 'dart:convert';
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

/// Appels du module « Stock matériel » (routes /stock/* du backend). Envoie le compte
/// connecté en X-Actor : chaque mouvement de stock garde qui l'a fait.
class StockService {
  StockService._();
  static final StockService instance = StockService._();

  String get _base => '${MongoService().baseUrl}/stock';

  Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    'X-Actor': MongoService().currentUser?.name ?? MongoService().currentUsineUser?.name ?? 'app',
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
    throw StockException(msg);
  }

  Future<dynamic> _get(String path) async => _decode(await http.get(Uri.parse('$_base$path'), headers: _headers));

  /// Accueil du module : catégories et chiffres clés.
  Future<StockMeta> meta() async => StockMeta.fromMap(Map<String, dynamic>.from(await _get('/meta')));
}
