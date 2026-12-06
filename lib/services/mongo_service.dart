import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/user.dart';
import '../models/farm.dart';
import '../models/audit_log.dart';
import '../models/lot.dart';
import '../models/weighing_session.dart';
import '../models/weight_standard.dart';
import '../models/weight_history_entry.dart';
import '../models/weekly_report.dart';
import '../models/usine.dart';
import '../models/usine_user.dart';
import '../models/poste.dart';
import '../models/poste_assignment.dart';
import '../models/raw_material.dart';
import '../models/formula.dart';
import '../models/reception.dart';
import '../models/raw_material_batch.dart';
import '../models/stock_loss.dart';
import '../models/cost_adjustment.dart';
import '../models/production_batch.dart';
import '../models/simulation.dart';
import '../models/feed_stock.dart';
import '../models/delivery.dart';
import '../models/delivery_resource.dart';
import '../models/client.dart';
import '../models/material_delivery.dart';
import '../models/usine_stats.dart';
import '../models/daily_report.dart';
import '../models/inventory_session.dart';
import '../models/stock_movement.dart';
import '../models/lot_headcount.dart';
import '../models/lot_egg_stock.dart';
import '../models/farm_feed_stock.dart';
import '../models/building_tracking.dart';
import '../models/current_headcount.dart';
import '../models/current_egg_stock.dart';
import '../models/farm_daily_report.dart';
import '../models/treatment_reference.dart';
import '../models/exit_reason.dart';
import '../models/farm_staff.dart';
import '../models/daily_report_notification.dart';
import '../models/cumul.dart';
import '../models/hatchery.dart';
import '../models/egg_shipment.dart';
import '../models/inventory_request.dart';
import './session_storage.dart';

/// Une ligne de comptage d'inventaire : [batchId] null = comptage global d'une matière,
/// renseigné = comptage d'un lot précis (matière « par lot »).
typedef InventoryCountEntry = ({
  String rawMaterialId,
  double countedQuantity,
  String? batchId,
});

class LicenseBlockedException implements Exception {
  final String reason;
  LicenseBlockedException(this.reason);
  @override
  String toString() => reason;
}

//Base en local : "http://192.168.1.187:8010"
//Base en production : "https://proavif.mirhosty.com"
class MongoService {
  static final MongoService _instance = MongoService._internal();
  /// Adresse du serveur. Par défaut le serveur local ; pour une compilation de diffusion
  /// (Codemagic, TestFlight) : flutter build ipa --dart-define=API_BASE_URL=https://...
  final String baseUrl = const String.fromEnvironment('API_BASE_URL', defaultValue: "http://192.168.1.187:8010");
  User? currentUser;
  String? connectionError;
  bool _isConnected = false;

  factory MongoService() {
    return _instance;
  }

  MongoService._internal();

  bool get isConnected => _isConnected;

  Future<void> connect() async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/users'))
          .timeout(const Duration(seconds: 5));
      if (response.statusCode == 200) {
        _isConnected = true;
        connectionError = null;
      } else {
        _isConnected = false;
        connectionError =
            "Serveur répond avec le statut: ${response.statusCode}";
      }
    } catch (e) {
      _isConnected = false;
      connectionError = e.toString();
      print("Erreur ApiService: $e");
    }
  }

  Future<User?> login(String name, String password) async {
    try {
      final response = await http.post(
        Uri.parse('$baseUrl/login'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'name': name, 'password': password}),
      );

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        currentUser = User.fromMap(data);
        return currentUser;
      } else if (response.statusCode == 403) {
        final data = jsonDecode(response.body);
        throw LicenseBlockedException(
          data['detail'] ?? "Application bloquée par l'administrateur.",
        );
      } else if (response.statusCode == 401) {
        throw Exception("Identifiants incorrects ou compte désactivé.");
      } else {
        throw Exception("Erreur lors de la connexion: ${response.statusCode}");
      }
    } on LicenseBlockedException {
      rethrow;
    } catch (e) {
      print("Erreur login: $e");
      rethrow;
    }
  }

  /// Consulte le statut de licence global de l'application (bloqué/actif, raison, expiration).
  /// En cas d'erreur réseau, retourne "non bloqué" pour ne pas empêcher l'usage hors-ligne.
  Future<Map<String, dynamic>> getLicenseStatus() async {
    try {
      final response = await http
          .get(Uri.parse('$baseUrl/license/status'))
          .timeout(const Duration(seconds: 6));
      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      }
    } catch (e) {
      print("Erreur getLicenseStatus: $e");
    }
    return {"is_blocked": false};
  }

  // Users CRUD
  Future<List<User>> getUsers() async {
    final response = await http.get(Uri.parse('$baseUrl/users'));
    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data.map((u) => User.fromMap(u)).toList();
    }
    return [];
  }

  Future<void> addUser(User user) async {
    await http.post(
      Uri.parse('$baseUrl/users'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(user.toMap()),
    );
  }

  Future<void> updateUser(User user) async {
    if (user.id == null) return;
    await http.put(
      Uri.parse('$baseUrl/users/${user.id}'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(user.toMap()),
    );
  }

  Future<void> toggleUserStatus(User user) async {
    if (user.id == null) return;
    final updatedUser = User(
      id: user.id,
      name: user.name,
      password: user.password,
      role: user.role,
      farmId: user.farmId,
      isActive: !user.isActive,
      language: user.language,
      scalePrecision: user.scalePrecision,
      canCreateEggShipments: user.canCreateEggShipments,
    );
    await updateUser(updatedUser);
  }

  Future<void> changePassword(
    String userId,
    String userName,
    String newPassword,
  ) async {
    // Note: The backend PUT /users/{id} can handle password change
    final response = await http.get(Uri.parse('$baseUrl/users'));
    if (response.statusCode == 200) {
      final List<dynamic> users = jsonDecode(response.body);
      final userData = users.firstWhere(
        (u) => u['_id'] == userId,
        orElse: () => null,
      );
      if (userData != null) {
        userData['password'] = newPassword;
        await http.put(
          Uri.parse('$baseUrl/users/$userId'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(userData),
        );
      }
    }
  }

  Future<void> updateUserPreferences(
    String userId,
    String language,
    int precision,
  ) async {
    final response = await http.get(Uri.parse('$baseUrl/users'));
    if (response.statusCode == 200) {
      final List<dynamic> users = jsonDecode(response.body);
      final userData = users.firstWhere(
        (u) => u['_id'] == userId,
        orElse: () => null,
      );
      if (userData != null) {
        userData['language'] = language;
        userData['scalePrecision'] = precision;
        await http.put(
          Uri.parse('$baseUrl/users/$userId'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(userData),
        );

        if (currentUser?.id == userId) {
          currentUser = User.fromMap(userData);
        }
      }
    }
  }

  Future<void> deleteUser(String id) async {
    await http.delete(Uri.parse('$baseUrl/users/$id'));
  }

  // Farms CRUD
  Future<List<Farm>> getFarms() async {
    final response = await http.get(Uri.parse('$baseUrl/farms'));
    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data.map((f) => Farm.fromMap(f)).toList();
    }
    return [];
  }

  Future<Farm?> getFarmById(String id) async {
    try {
      final response = await http.get(Uri.parse('$baseUrl/farms/$id'));
      if (response.statusCode == 200) {
        return Farm.fromMap(jsonDecode(response.body));
      }
    } catch (e) {
      print("Erreur getFarmById: $e");
    }

    // Fallback: search in list if endpoint fails
    final farms = await getFarms();
    try {
      return farms.firstWhere((f) => f.id == id);
    } catch (e) {
      return null;
    }
  }

  Future<void> addFarm(Farm farm) async {
    await http.post(
      Uri.parse('$baseUrl/farms'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(farm.toMap()),
    );
  }

  Future<void> updateFarm(Farm farm) async {
    // The backend doesn't have PUT /farms/{id} in the list, but usually it's there.
    // Given the prompt list, I might have to delete and re-add or ask.
    // But I'll assume standard CRUD if needed, or just skip if not in the list.
    // The list only has GET /farms, POST /farms, DELETE /farms/{id}.
    // If I need to update, I'll delete and re-add for now as a workaround if PUT is missing.
    if (farm.id == null) return;
    await deleteFarm(farm.id!);
    await addFarm(farm);
  }

  /// Bascule un bâtiment en production (ou non) sans toucher à son id.
  Future<bool> setFarmProduction(String id, bool isProduction) async {
    final response = await http.patch(
      Uri.parse('$baseUrl/farms/$id/production'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'isProduction': isProduction}),
    );
    return response.statusCode == 200;
  }

  /// Définit le lot en cours d'une ferme (null = retour au calcul automatique par pesée).
  Future<bool> setFarmCurrentLot(String id, String? lotNumber) async {
    final response = await http.patch(
      Uri.parse('$baseUrl/farms/$id/current-lot'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'lotNumber': lotNumber}),
    );
    return response.statusCode == 200;
  }

  Future<void> deleteFarm(String id) async {
    await http.delete(Uri.parse('$baseUrl/farms/$id'));
  }

  // Lots CRUD
  Future<List<Lot>> getLots() async {
    final response = await http.get(Uri.parse('$baseUrl/lots'));
    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data.map((l) => Lot.fromMap(l)).toList();
    }
    return [];
  }

  Future<void> addLot(Lot lot) async {
    await http.post(
      Uri.parse('$baseUrl/lots'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(lot.toMap()),
    );
  }

  Future<void> updateLot(Lot lot) async {
    if (lot.id == null) return;
    await http.put(
      Uri.parse('$baseUrl/lots/${lot.id}'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(lot.toMap()),
    );
  }

  Future<void> deleteLot(String id) async {
    await http.delete(Uri.parse('$baseUrl/lots/$id'));
  }

  // ---- Usine Aliment : Usines CRUD ----
  Future<List<Usine>> getUsines() async {
    final response = await http.get(Uri.parse('$baseUrl/usines'));
    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data.map((u) => Usine.fromMap(u)).toList();
    }
    return [];
  }

  Future<void> addUsine(Usine usine) async {
    await http.post(
      Uri.parse('$baseUrl/usines'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(usine.toMap()),
    );
  }

  Future<void> updateUsine(Usine usine) async {
    if (usine.id == null) return;
    await http.put(
      Uri.parse('$baseUrl/usines/${usine.id}'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(usine.toMap()),
    );
  }

  Future<void> deleteUsine(String id) async {
    await http.delete(Uri.parse('$baseUrl/usines/$id'));
  }

  // ---- Usine Aliment : session courante (utilisateur usine connecté) ----
  UsineUser? currentUsineUser;

  /// Un seul écran de connexion pour toute l'app : le serveur cherche le couple
  /// (nom, mot de passe) dans les deux collections (users de ferme puis usine_users) et
  /// indique lequel a matché. Comme ce couple ne peut jamais exister dans les deux à la
  /// fois (contrôle fait à la création/édition des comptes), il n'y a jamais d'ambiguïté.
  /// Renvoie 'user' ou 'usine_user' dans `accountType`, null si identifiants incorrects.
  /// Lève [LicenseBlockedException] si l'app est bloquée par l'admin.
  Future<String?> unifiedLogin(String name, String password) async {
    final response = await http.post(
      Uri.parse('$baseUrl/auth/login'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'name': name, 'password': password}),
    );
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      final accountType = data['accountType'] as String;
      if (accountType == 'user') {
        currentUser = User.fromMap(data['user']);
      } else {
        // `modules` est renvoyé par /auth/login comme clé top-level (calculée à partir
        // des permissions des postes affectés), pas dans `user` lui-même — il faut la
        // fusionner avant de construire le UsineUser, sinon fromMap retombe sur son
        // défaut ['usine'] et le choix de module (voir UsineModuleChoiceScreen) n'apparaît
        // jamais.
        final usineUserMap = Map<String, dynamic>.from(data['user'] as Map);
        if (data['modules'] != null) {
          usineUserMap['modules'] = data['modules'];
        }
        currentUsineUser = UsineUser.fromMap(usineUserMap);
      }
      return accountType;
    } else if (response.statusCode == 403) {
      final data = jsonDecode(response.body);
      throw LicenseBlockedException(
        data['detail'] ?? "Application bloquée par l'administrateur.",
      );
    }
    return null;
  }

  void logoutUsineUser() {
    currentUsineUser = null;
  }

  // ---- Usine Aliment : Utilisateurs usine CRUD (distincts des users de ferme) ----
  Future<List<UsineUser>> getUsineUsers() async {
    final response = await http.get(Uri.parse('$baseUrl/usine-users'));
    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data.map((u) => UsineUser.fromMap(u)).toList();
    }
    return [];
  }

  /// Renvoie l'utilisateur créé (avec son id) pour permettre une affectation immédiate.
  Future<UsineUser?> addUsineUser(UsineUser user) async {
    final response = await http.post(
      Uri.parse('$baseUrl/usine-users'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(user.toMap()),
    );
    if (response.statusCode == 201) {
      return UsineUser.fromMap(jsonDecode(response.body));
    }
    return null;
  }

  Future<void> updateUsineUser(UsineUser user) async {
    if (user.id == null) return;
    await http.put(
      Uri.parse('$baseUrl/usine-users/${user.id}'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(user.toMap()),
    );
  }

  Future<void> deleteUsineUser(String id) async {
    await http.delete(Uri.parse('$baseUrl/usine-users/$id'));
  }

  // ---- Usine Aliment : Postes CRUD ----
  Future<List<Poste>> getPostes() async {
    final response = await http.get(Uri.parse('$baseUrl/postes'));
    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data.map((p) => Poste.fromMap(p)).toList();
    }
    return [];
  }

  Future<void> addPoste(Poste poste) async {
    await http.post(
      Uri.parse('$baseUrl/postes'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(poste.toMap()),
    );
  }

  Future<void> updatePoste(Poste poste) async {
    if (poste.id == null) return;
    await http.put(
      Uri.parse('$baseUrl/postes/${poste.id}'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(poste.toMap()),
    );
  }

  Future<void> deletePoste(String id) async {
    await http.delete(Uri.parse('$baseUrl/postes/$id'));
  }

  // ---- Usine Aliment : Affectations poste <-> utilisateur <-> usine ----
  Future<List<PosteAssignment>> getPosteAssignments({
    String? userId,
    String? usineId,
  }) async {
    final queryParams = <String, String>{};
    if (userId != null) queryParams['userId'] = userId;
    if (usineId != null) queryParams['usineId'] = usineId;
    final uri = Uri.parse(
      '$baseUrl/poste-assignments',
    ).replace(queryParameters: queryParams.isEmpty ? null : queryParams);
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data.map((a) => PosteAssignment.fromMap(a)).toList();
    }
    return [];
  }

  Future<void> addPosteAssignment(PosteAssignment assignment) async {
    await http.post(
      Uri.parse('$baseUrl/poste-assignments'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(assignment.toMap()),
    );
  }

  Future<void> deletePosteAssignment(String id) async {
    await http.delete(Uri.parse('$baseUrl/poste-assignments/$id'));
  }

  // ---- Usine Aliment : Matières premières CRUD (référentiel par usine) ----
  Future<List<RawMaterial>> getRawMaterials(String usineId) async {
    final uri = Uri.parse(
      '$baseUrl/raw-materials',
    ).replace(queryParameters: {'usineId': usineId});
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data.map((m) => RawMaterial.fromMap(m)).toList();
    }
    return [];
  }

  Future<MaterialFiche?> getMaterialFiche(String materialId) async {
    final response = await http.get(
      Uri.parse('$baseUrl/raw-materials/$materialId/fiche'),
    );
    if (response.statusCode == 200) {
      return MaterialFiche.fromMap(jsonDecode(response.body));
    }
    return null;
  }

  Future<void> addRawMaterial(RawMaterial material) async {
    final uri = Uri.parse(
      '$baseUrl/raw-materials',
    ).replace(queryParameters: {'performedBy': _performedBy});
    await http.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(material.toMap()),
    );
  }

  Future<void> updateRawMaterial(RawMaterial material) async {
    if (material.id == null) return;
    final uri = Uri.parse(
      '$baseUrl/raw-materials/${material.id}',
    ).replace(queryParameters: {'performedBy': _performedBy});
    await http.put(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(material.toMap()),
    );
  }

  Future<void> deleteRawMaterial(String id) async {
    final uri = Uri.parse(
      '$baseUrl/raw-materials/$id',
    ).replace(queryParameters: {'performedBy': _performedBy});
    await http.delete(uri);
  }

  // ---- Usine Aliment : Formules CRUD (référentiel par usine) ----
  Future<List<Formula>> getFormulas(String usineId) async {
    final uri = Uri.parse(
      '$baseUrl/formulas',
    ).replace(queryParameters: {'usineId': usineId});
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data.map((f) => Formula.fromMap(f)).toList();
    }
    return [];
  }

  /// Tous les aliments de l'application, toutes usines confondues — une ferme (module Rapport
  /// Journalier) n'appartient à aucune usine en particulier, contrairement aux écrans usine
  /// qui filtrent toujours par usineId.
  Future<List<Formula>> getAllFormulas() async {
    final response = await http.get(Uri.parse('$baseUrl/formulas'));
    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data.map((f) => Formula.fromMap(f)).toList();
    }
    return [];
  }

  /// Renvoie un message d'erreur (ex. boucle détectée, aliment pas autorisé comme
  /// ingrédient) si le serveur refuse l'enregistrement, ou null si tout s'est bien passé —
  /// sans ça, un refus côté serveur se refermait silencieusement comme un succès.
  Future<String?> addFormula(Formula formula) async {
    final uri = Uri.parse(
      '$baseUrl/formulas',
    ).replace(queryParameters: {'performedBy': _performedBy});
    final response = await http.post(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(formula.toMap()),
    );
    if (response.statusCode == 201) return null;
    return _extractError(response);
  }

  Future<String?> updateFormula(Formula formula) async {
    if (formula.id == null) return 'Formule sans identifiant';
    final uri = Uri.parse(
      '$baseUrl/formulas/${formula.id}',
    ).replace(queryParameters: {'performedBy': _performedBy});
    final response = await http.put(
      uri,
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(formula.toMap()),
    );
    if (response.statusCode == 200) return null;
    return _extractError(response);
  }

  String _extractError(http.Response response) {
    try {
      return jsonDecode(response.body)['detail']?.toString() ??
          'Erreur inconnue';
    } catch (_) {
      return 'Erreur inconnue';
    }
  }

  // ---- Usine Aliment : Réceptions (approvisionnement) ----
  Future<List<Reception>> getReceptions({
    String? usineId,
    String? status,
    String? rawMaterialId,
  }) async {
    final queryParams = <String, String>{};
    if (usineId != null) queryParams['usineId'] = usineId;
    if (status != null) queryParams['status'] = status;
    if (rawMaterialId != null) queryParams['rawMaterialId'] = rawMaterialId;
    final uri = Uri.parse(
      '$baseUrl/receptions',
    ).replace(queryParameters: queryParams.isEmpty ? null : queryParams);
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data.map((r) => Reception.fromMap(r)).toList();
    }
    return [];
  }

  /// Nom affiché comme auteur des écritures du module Usine Aliment (réceptions, pertes,
  /// ajustements, inventaires...) — "Admin" par défaut sur le chemin admin/test, sans
  /// utilisateur usine connecté.
  String get _performedBy => currentUsineUser?.name ?? 'Admin';

  /// Renvoie la réception créée (toujours "en_attente" à ce stade, jamais valorisée par
  /// cet appel) — pour permettre, si l'utilisateur a saisi un prix, de l'enchaîner
  /// immédiatement avec un appel à valorizeReception sur son id.
  Future<Reception?> addReception(Reception reception) async {
    final response = await http.post(
      Uri.parse('$baseUrl/receptions'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(reception.toCreateMap(performedBy: _performedBy)),
    );
    if (response.statusCode == 201) {
      return Reception.fromMap(jsonDecode(response.body));
    }
    return null;
  }

  /// Renvoie un message d'erreur (côté serveur) si la valorisation échoue, sinon null.
  Future<String?> valorizeReception(String id, double unitPrice) async {
    final response = await http.post(
      Uri.parse('$baseUrl/receptions/$id/valorize'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'unitPrice': unitPrice, 'performedBy': _performedBy}),
    );
    if (response.statusCode == 200) return null;
    try {
      return jsonDecode(response.body)['detail']?.toString() ??
          'Erreur inconnue';
    } catch (_) {
      return 'Erreur inconnue';
    }
  }

  /// Annule une réception encore en attente de prix (jamais une déjà valorisée, où le
  /// stock a pu bouger depuis) — motif obligatoire, réception conservée dans l'historique
  /// avec le statut "annulée". Renvoie un message d'erreur si l'annulation échoue, sinon
  /// null.
  Future<String?> cancelReception(String id, String reason) async {
    final response = await http.post(
      Uri.parse('$baseUrl/receptions/$id/cancel'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'reason': reason, 'performedBy': _performedBy}),
    );
    if (response.statusCode == 200) return null;
    try {
      return jsonDecode(response.body)['detail']?.toString() ??
          'Erreur inconnue';
    } catch (_) {
      return 'Erreur inconnue';
    }
  }

  // ---- Usine Aliment : Lots de matières premières (« par lot ») ----
  Future<List<RawMaterialBatch>> getRawMaterialBatches({
    String? usineId,
    String? rawMaterialId,
    String? status,
  }) async {
    final queryParams = <String, String>{};
    if (usineId != null) queryParams['usineId'] = usineId;
    if (rawMaterialId != null) queryParams['rawMaterialId'] = rawMaterialId;
    if (status != null) queryParams['status'] = status;
    final uri = Uri.parse(
      '$baseUrl/raw-material-batches',
    ).replace(queryParameters: queryParams.isEmpty ? null : queryParams);
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data.map((b) => RawMaterialBatch.fromMap(b)).toList();
    }
    return [];
  }

  /// Historique paginé de tous les lots d'une usine (toutes matières « par lot »
  /// confondues sauf filtre), trié du plus récent au plus ancien — tout le tri et le
  /// filtrage se font côté serveur, jamais un chargement complet côté client.
  Future<RawMaterialBatchPage> getRawMaterialBatchesHistory({
    required String usineId,
    String? rawMaterialId,
    String? status,
    int limit = 30,
    int skip = 0,
  }) async {
    final queryParams = <String, String>{
      'usineId': usineId,
      'limit': '$limit',
      'skip': '$skip',
    };
    if (rawMaterialId != null) queryParams['rawMaterialId'] = rawMaterialId;
    if (status != null) queryParams['status'] = status;
    final uri = Uri.parse(
      '$baseUrl/raw-material-batches/history',
    ).replace(queryParameters: queryParams);
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return RawMaterialBatchPage.fromMap(jsonDecode(response.body));
    }
    return RawMaterialBatchPage(
      totalCount: 0,
      items: [],
      limit: limit,
      skip: skip,
    );
  }

  /// Historique paginé des mouvements (approvisionnement ET décrément) d'UNE matière
  /// première OU d'UN aliment précis — jamais les deux à la fois. Tri et pagination faits
  /// côté serveur (voir GET /stats/stock-movements).
  Future<StockMovementPage> getStockMovements({
    String? rawMaterialId,
    String? formulaId,
    int limit = 30,
    int skip = 0,
  }) async {
    final queryParams = <String, String>{'limit': '$limit', 'skip': '$skip'};
    if (rawMaterialId != null) queryParams['rawMaterialId'] = rawMaterialId;
    if (formulaId != null) queryParams['formulaId'] = formulaId;
    final uri = Uri.parse(
      '$baseUrl/stats/stock-movements',
    ).replace(queryParameters: queryParams);
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return StockMovementPage.fromMap(jsonDecode(response.body));
    }
    return StockMovementPage(
      totalCount: 0,
      items: [],
      limit: limit,
      skip: skip,
    );
  }

  Future<String?> closeRawMaterialBatch(
    String id,
    double countedQuantity,
    String reason,
  ) async {
    final response = await http.post(
      Uri.parse('$baseUrl/raw-material-batches/$id/close'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'countedQuantity': countedQuantity,
        'reason': reason,
        'performedBy': _performedBy,
      }),
    );
    if (response.statusCode == 200) return null;
    try {
      return jsonDecode(response.body)['detail']?.toString() ??
          'Erreur inconnue';
    } catch (_) {
      return 'Erreur inconnue';
    }
  }

  // ---- Usine Aliment : Pertes / avaries (matières « globales ») ----
  Future<List<StockLoss>> getStockLosses({
    String? usineId,
    String? rawMaterialId,
  }) async {
    final queryParams = <String, String>{};
    if (usineId != null) queryParams['usineId'] = usineId;
    if (rawMaterialId != null) queryParams['rawMaterialId'] = rawMaterialId;
    final uri = Uri.parse(
      '$baseUrl/stock-losses',
    ).replace(queryParameters: queryParams.isEmpty ? null : queryParams);
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data.map((l) => StockLoss.fromMap(l)).toList();
    }
    return [];
  }

  Future<String?> declareStockLoss(StockLoss loss) async {
    final body = loss.toCreateMap()..['performedBy'] = _performedBy;
    final response = await http.post(
      Uri.parse('$baseUrl/stock-losses'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );
    if (response.statusCode == 201) return null;
    try {
      return jsonDecode(response.body)['detail']?.toString() ??
          'Erreur inconnue';
    } catch (_) {
      return 'Erreur inconnue';
    }
  }

  // ---- Usine Aliment : Ajustement manuel du CUMP (matières « globales ») ----
  Future<List<CostAdjustment>> getCostAdjustments({
    String? usineId,
    String? rawMaterialId,
  }) async {
    final queryParams = <String, String>{};
    if (usineId != null) queryParams['usineId'] = usineId;
    if (rawMaterialId != null) queryParams['rawMaterialId'] = rawMaterialId;
    final uri = Uri.parse(
      '$baseUrl/cost-adjustments',
    ).replace(queryParameters: queryParams.isEmpty ? null : queryParams);
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data.map((a) => CostAdjustment.fromMap(a)).toList();
    }
    return [];
  }

  Future<String?> adjustRawMaterialCost(
    String rawMaterialId,
    double newCost,
    String reason,
  ) async {
    final response = await http.post(
      Uri.parse('$baseUrl/cost-adjustments/$rawMaterialId'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'newCost': newCost,
        'reason': reason,
        'performedBy': _performedBy,
      }),
    );
    if (response.statusCode == 201) return null;
    try {
      return jsonDecode(response.body)['detail']?.toString() ??
          'Erreur inconnue';
    } catch (_) {
      return 'Erreur inconnue';
    }
  }

  // ---- Usine Aliment : Inventaire ----
  /// Chaque entrée compte soit une matière « globale » ([batchId] null, écart imputé au
  /// CUMP global), soit un lot précis d'une matière « par lot » ([batchId] renseigné,
  /// écart imputé à CE lot) — une matière « par lot » avec plusieurs lots actifs peut donc
  /// avoir plusieurs entrées, une par lot. Renvoie la liste des écarts appliqués.
  Future<List<Map<String, dynamic>>> applyInventory(
    String usineId,
    List<InventoryCountEntry> counts, {
    String? comment,
  }) async {
    final body = {
      'usineId': usineId,
      'counts': counts
          .map(
            (c) => {
              'rawMaterialId': c.rawMaterialId,
              'countedQuantity': c.countedQuantity,
              if (c.batchId != null) 'batchId': c.batchId,
            },
          )
          .toList(),
      'comment': comment,
      'performedBy': _performedBy,
    };
    final response = await http.post(
      Uri.parse('$baseUrl/inventory/apply'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );
    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data.cast<Map<String, dynamic>>();
    }
    return [];
  }

  /// Historique paginé (par défaut 50) des inventaires réalisés — y compris ceux sans
  /// le moindre écart, pour que "un inventaire a été fait le XX/XX" reste toujours
  /// traçable. [scope] : "matieres" | "aliments" | null (tous, rarement utile côté écran).
  Future<InventorySessionPage> getInventorySessions(
    String usineId, {
    String? scope,
    int limit = 50,
    int skip = 0,
  }) async {
    final queryParams = {
      'usineId': usineId,
      'limit': '$limit',
      'skip': '$skip',
    };
    if (scope != null) queryParams['scope'] = scope;
    final uri = Uri.parse(
      '$baseUrl/inventory/sessions',
    ).replace(queryParameters: queryParams);
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return InventorySessionPage.fromMap(jsonDecode(response.body));
    }
    return InventorySessionPage(
      totalCount: 0,
      items: [],
      limit: limit,
      skip: skip,
    );
  }

  /// Inventaire du stock d'aliment produit : comptage global par référence (les lots de
  /// production ne sont pas physiquement séparables une fois stockés). L'écart est
  /// réparti automatiquement (FIFO) sur les lots actifs côté serveur.
  Future<List<Map<String, dynamic>>> applyFeedInventory(
    String usineId,
    List<({String formulaId, double countedQuantity})> counts, {
    String? comment,
  }) async {
    final body = {
      'usineId': usineId,
      'counts': counts
          .map(
            (c) => {
              'formulaId': c.formulaId,
              'countedQuantity': c.countedQuantity,
            },
          )
          .toList(),
      'comment': comment,
      'performedBy': _performedBy,
    };
    final response = await http.post(
      Uri.parse('$baseUrl/inventory/apply-feed'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );
    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data.cast<Map<String, dynamic>>();
    }
    return [];
  }

  // ---- Usine Aliment : Simulation & optimisation ----
  Future<List<SimulationLine>> simulateProduction(String usineId) async {
    final uri = Uri.parse(
      '$baseUrl/simulation',
    ).replace(queryParameters: {'usineId': usineId});
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return (data['lines'] as List<dynamic>)
          .map((l) => SimulationLine.fromMap(l))
          .toList();
    }
    return [];
  }

  /// Plan optimisé (programmation linéaire). Renvoie null si le calcul échoue (ex. pas
  /// de formule active) — le message d'erreur serveur est alors dans [error].
  Future<({OptimizationResult? result, String? error})> optimizeProduction(
    String usineId,
  ) async {
    final uri = Uri.parse(
      '$baseUrl/simulation/optimize',
    ).replace(queryParameters: {'usineId': usineId});
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return (
        result: OptimizationResult.fromMap(jsonDecode(response.body)),
        error: null,
      );
    }
    try {
      return (
        result: null,
        error:
            jsonDecode(response.body)['detail']?.toString() ??
            'Erreur inconnue',
      );
    } catch (_) {
      return (result: null, error: 'Erreur inconnue');
    }
  }

  // ---- Usine Aliment : Production & coût de revient ----
  Future<ProductionCheckResult> checkProduction(
    String usineId,
    String formulaId,
    double quantityTarget,
  ) async {
    final response = await http.post(
      Uri.parse('$baseUrl/production/check'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'usineId': usineId,
        'formulaId': formulaId,
        'quantityTarget': quantityTarget,
      }),
    );
    if (response.statusCode == 200) {
      return ProductionCheckResult.fromMap(jsonDecode(response.body));
    }
    return ProductionCheckResult(canLaunch: false, lines: []);
  }

  /// Lance la fabrication — ne touche pas encore le stock (ni matières premières ni
  /// aliment produit), seulement une estimation du coût affichée jusqu'à la validation
  /// comptable, qui seule consomme réellement le stock / les lots FIFO. Renvoie le lot
  /// créé si succès, ou un message d'erreur serveur sinon.
  Future<({ProductionBatch? batch, String? error})> launchProduction({
    required String usineId,
    required String formulaId,
    required double quantityTarget,
    required double actualQuantityProduced,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/production/launch'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'usineId': usineId,
        'formulaId': formulaId,
        'quantityTarget': quantityTarget,
        'actualQuantityProduced': actualQuantityProduced,
        'performedBy': _performedBy,
      }),
    );
    if (response.statusCode == 201) {
      return (
        batch: ProductionBatch.fromMap(jsonDecode(response.body)),
        error: null,
      );
    }
    try {
      return (
        batch: null,
        error:
            jsonDecode(response.body)['detail']?.toString() ??
            'Erreur inconnue',
      );
    } catch (_) {
      return (batch: null, error: 'Erreur inconnue');
    }
  }

  Future<List<ProductionBatch>> getProductionBatches({
    String? usineId,
    String? status,
  }) async {
    final queryParams = <String, String>{};
    if (usineId != null) queryParams['usineId'] = usineId;
    if (status != null) queryParams['status'] = status;
    final uri = Uri.parse(
      '$baseUrl/production',
    ).replace(queryParameters: queryParams.isEmpty ? null : queryParams);
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data.map((b) => ProductionBatch.fromMap(b)).toList();
    }
    return [];
  }

  /// Écran 18 — validation comptable : c'est ce seul appel qui consomme réellement le
  /// stock (matières premières et aliment-ingrédient FIFO) et alimente le stock d'aliment
  /// fini. Peut échouer avec un message "Stock insuffisant..." si le stock a changé depuis
  /// le lancement de cette fabrication — à afficher tel quel au comptable.
  Future<String?> validateProduction(
    String id, {
    double adjustment = 0,
    String? adjustmentReason,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/production/$id/validate'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'adjustment': adjustment,
        'adjustmentReason': adjustmentReason,
        'performedBy': _performedBy,
      }),
    );
    if (response.statusCode == 200) return null;
    try {
      return jsonDecode(response.body)['detail']?.toString() ??
          'Erreur inconnue';
    } catch (_) {
      return 'Erreur inconnue';
    }
  }

  /// Écran 17 — clôture : corrige la quantité réellement produite (pesée de sortie,
  /// souvent connue après le lancement) puis reste en brouillon ou part au comptable.
  Future<String?> closeProduction(
    String id, {
    required double actualQuantityProduced,
    required bool sendToAccountant,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/production/$id/close'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'actualQuantityProduced': actualQuantityProduced,
        'sendToAccountant': sendToAccountant,
        'performedBy': _performedBy,
      }),
    );
    if (response.statusCode == 200) return null;
    try {
      return jsonDecode(response.body)['detail']?.toString() ??
          'Erreur inconnue';
    } catch (_) {
      return 'Erreur inconnue';
    }
  }

  /// Écran 19 — « Renvoyer » : la comptabilité signale un problème sur le lot. Le stock n'a
  /// pas encore bougé à ce stade (il ne bouge qu'à la validation) — un simple drapeau
  /// tracé, rien à annuler côté stock.
  Future<String?> rejectProduction(String id, String reason) async {
    final response = await http.post(
      Uri.parse('$baseUrl/production/$id/reject'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'reason': reason, 'performedBy': _performedBy}),
    );
    if (response.statusCode == 200) return null;
    try {
      return jsonDecode(response.body)['detail']?.toString() ??
          'Erreur inconnue';
    } catch (_) {
      return 'Erreur inconnue';
    }
  }

  // ---- Usine Aliment : Stock & livraison ----

  Future<List<FeedStockSummary>> getFeedStock(String usineId) async {
    final uri = Uri.parse(
      '$baseUrl/feed-stock',
    ).replace(queryParameters: {'usineId': usineId});
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return (data['items'] as List<dynamic>)
          .map((i) => FeedStockSummary.fromMap(i))
          .toList();
    }
    return [];
  }

  Future<String?> getCurrentLotForFarm(String farmName) async {
    final uri = Uri.parse(
      '$baseUrl/deliveries/current-lot',
    ).replace(queryParameters: {'farmName': farmName});
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return jsonDecode(response.body)['lotNumber'] as String?;
    }
    return null;
  }

  Future<({Delivery? delivery, String? error})> createDelivery({
    required String usineId,
    required String formulaId,
    required String farmName,
    required double quantity,
    String? driverName,
    String? vehicle,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/deliveries'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'usineId': usineId,
        'formulaId': formulaId,
        'farmName': farmName,
        'quantity': quantity,
        'driverName': driverName,
        'vehicle': vehicle,
        'performedBy': _performedBy,
      }),
    );
    if (response.statusCode == 201) {
      return (
        delivery: Delivery.fromMap(jsonDecode(response.body)),
        error: null,
      );
    }
    try {
      return (
        delivery: null,
        error:
            jsonDecode(response.body)['detail']?.toString() ??
            'Erreur inconnue',
      );
    } catch (_) {
      return (delivery: null, error: 'Erreur inconnue');
    }
  }

  /// Plusieurs aliments livrés en même temps (même camion/chauffeur, même ferme) — un
  /// Delivery par ligne côté serveur, tous rattachés au même deliveryGroupId.
  Future<({List<Delivery> deliveries, String? error})> createDeliveryBatch({
    required String usineId,
    required String farmName,
    required List<({String formulaId, double quantity})> lines,
    String? driverName,
    String? vehicle,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/deliveries/batch'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'usineId': usineId,
        'farmName': farmName,
        'driverName': driverName,
        'vehicle': vehicle,
        'performedBy': _performedBy,
        'lines': lines.map((l) => {'formulaId': l.formulaId, 'quantity': l.quantity}).toList(),
      }),
    );
    if (response.statusCode == 201) {
      final data = jsonDecode(response.body);
      return (
        deliveries: (data['deliveries'] as List<dynamic>)
            .map((d) => Delivery.fromMap(d as Map<String, dynamic>))
            .toList(),
        error: null,
      );
    }
    try {
      return (
        deliveries: <Delivery>[],
        error: jsonDecode(response.body)['detail']?.toString() ?? 'Erreur inconnue',
      );
    } catch (_) {
      return (deliveries: <Delivery>[], error: 'Erreur inconnue');
    }
  }

  Future<DeliveryPagedResult> getDeliveries({
    required String usineId,
    String? formulaId,
    String? farmName,
    String sortBy = 'createdAt',
    String sortOrder = 'desc',
    int skip = 0,
    int limit = 30,
  }) async {
    final queryParams = <String, String>{
      'usineId': usineId,
      'sortBy': sortBy,
      'sortOrder': sortOrder,
      'skip': '$skip',
      'limit': '$limit',
    };
    if (formulaId != null) queryParams['formulaId'] = formulaId;
    if (farmName != null) queryParams['farmName'] = farmName;
    final uri = Uri.parse(
      '$baseUrl/deliveries',
    ).replace(queryParameters: queryParams);
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return DeliveryPagedResult.fromMap(jsonDecode(response.body));
    }
    return DeliveryPagedResult(
      totalCount: 0,
      data: [],
      limit: limit,
      skip: skip,
    );
  }

  /// Valide une livraison en attente : c'est ici, pas à la création, que le stock
  /// d'aliment est réellement attribué (FIFO) et déduit.
  Future<String?> validateDelivery(String id) async {
    final response = await http.post(
      Uri.parse('$baseUrl/deliveries/$id/validate'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'performedBy': _performedBy}),
    );
    if (response.statusCode == 200) return null;
    try {
      return jsonDecode(response.body)['detail']?.toString() ??
          'Erreur inconnue';
    } catch (_) {
      return 'Erreur inconnue';
    }
  }

  /// Valide en un geste toutes les livraisons en attente d'un même groupe (plusieurs
  /// aliments livrés ensemble, voir createDeliveryBatch).
  Future<String?> validateDeliveryGroup(String groupId) async {
    final response = await http.post(
      Uri.parse('$baseUrl/deliveries/group/$groupId/validate'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'performedBy': _performedBy}),
    );
    if (response.statusCode == 200) return null;
    try {
      return jsonDecode(response.body)['detail']?.toString() ?? 'Erreur inconnue';
    } catch (_) {
      return 'Erreur inconnue';
    }
  }

  /// Annule (ou rejette, si encore en attente) une livraison : si le stock avait déjà
  /// été déduit (livraison validée), il revient sur les lots d'où il venait — jamais un
  /// simple retrait de l'historique.
  Future<String?> cancelDelivery(String id, String reason) async {
    final response = await http.post(
      Uri.parse('$baseUrl/deliveries/$id/cancel'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'reason': reason, 'performedBy': _performedBy}),
    );
    if (response.statusCode == 200) return null;
    try {
      return jsonDecode(response.body)['detail']?.toString() ??
          'Erreur inconnue';
    } catch (_) {
      return 'Erreur inconnue';
    }
  }

  // ---- Usine Aliment : Chauffeurs & véhicules (référentiel de la logistique) ----

  Future<List<DeliveryResource>> getDrivers(String usineId) async {
    final uri = Uri.parse(
      '$baseUrl/delivery-resources/drivers',
    ).replace(queryParameters: {'usineId': usineId});
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return (jsonDecode(response.body) as List)
          .map((d) => DeliveryResource.fromMap(d))
          .toList();
    }
    return [];
  }

  Future<String?> createDriver(String usineId, String name) async {
    final response = await http.post(
      Uri.parse('$baseUrl/delivery-resources/drivers'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'usineId': usineId, 'name': name, 'isActive': true}),
    );
    return response.statusCode == 201 ? null : 'Erreur inconnue';
  }

  Future<String?> updateDriver(
    String id,
    String usineId,
    String name,
    bool isActive,
  ) async {
    final response = await http.put(
      Uri.parse('$baseUrl/delivery-resources/drivers/$id'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'usineId': usineId,
        'name': name,
        'isActive': isActive,
      }),
    );
    return response.statusCode == 200 ? null : 'Erreur inconnue';
  }

  Future<String?> deleteDriver(String id) async {
    final response = await http.delete(
      Uri.parse('$baseUrl/delivery-resources/drivers/$id'),
    );
    return response.statusCode == 200 ? null : 'Erreur inconnue';
  }

  Future<List<DeliveryResource>> getVehicles(String usineId) async {
    final uri = Uri.parse(
      '$baseUrl/delivery-resources/vehicles',
    ).replace(queryParameters: {'usineId': usineId});
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return (jsonDecode(response.body) as List)
          .map((d) => DeliveryResource.fromMap(d))
          .toList();
    }
    return [];
  }

  Future<String?> createVehicle(String usineId, String name) async {
    final response = await http.post(
      Uri.parse('$baseUrl/delivery-resources/vehicles'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'usineId': usineId, 'name': name, 'isActive': true}),
    );
    return response.statusCode == 201 ? null : 'Erreur inconnue';
  }

  Future<String?> updateVehicle(
    String id,
    String usineId,
    String name,
    bool isActive,
  ) async {
    final response = await http.put(
      Uri.parse('$baseUrl/delivery-resources/vehicles/$id'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'usineId': usineId,
        'name': name,
        'isActive': isActive,
      }),
    );
    return response.statusCode == 200 ? null : 'Erreur inconnue';
  }

  Future<String?> deleteVehicle(String id) async {
    final response = await http.delete(
      Uri.parse('$baseUrl/delivery-resources/vehicles/$id'),
    );
    return response.statusCode == 200 ? null : 'Erreur inconnue';
  }

  // ---- Usine Aliment : Clients (livraison de matières premières) ----
  // Permission dédiée (manageClients / viewClients), distincte de manageDelivery qui
  // gère les livraisons elles-mêmes ainsi que les chauffeurs/véhicules.

  Future<List<Client>> getClients(String usineId) async {
    final uri = Uri.parse(
      '$baseUrl/clients',
    ).replace(queryParameters: {'usineId': usineId});
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return (jsonDecode(response.body) as List)
          .map((c) => Client.fromMap(c))
          .toList();
    }
    return [];
  }

  Future<String?> createClient(String usineId, String name) async {
    final response = await http.post(
      Uri.parse('$baseUrl/clients'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'usineId': usineId, 'name': name, 'isActive': true}),
    );
    return response.statusCode == 201 ? null : 'Erreur inconnue';
  }

  Future<String?> updateClient(
    String id,
    String usineId,
    String name,
    bool isActive,
  ) async {
    final response = await http.put(
      Uri.parse('$baseUrl/clients/$id'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'usineId': usineId,
        'name': name,
        'isActive': isActive,
      }),
    );
    return response.statusCode == 200 ? null : 'Erreur inconnue';
  }

  Future<String?> deleteClient(String id) async {
    final response = await http.delete(Uri.parse('$baseUrl/clients/$id'));
    return response.statusCode == 200 ? null : 'Erreur inconnue';
  }

  // ---- Usine Aliment : Livraisons de matières premières aux clients ----
  // Même cycle de vie que /deliveries (aliment -> ferme, voir plus haut) : créée en
  // attente, stock déduit à la validation (FIFO si « par lot », CUMP si gestion
  // globale), restitué à l'annulation.

  Future<({MaterialDelivery? delivery, String? error})> createMaterialDelivery({
    required String usineId,
    required String rawMaterialId,
    required String clientName,
    required double quantity,
    String? driverName,
    String? vehicle,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/material-deliveries'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'usineId': usineId,
        'rawMaterialId': rawMaterialId,
        'clientName': clientName,
        'quantity': quantity,
        'driverName': driverName,
        'vehicle': vehicle,
        'performedBy': _performedBy,
      }),
    );
    if (response.statusCode == 201) {
      return (
        delivery: MaterialDelivery.fromMap(jsonDecode(response.body)),
        error: null,
      );
    }
    try {
      return (
        delivery: null,
        error:
            jsonDecode(response.body)['detail']?.toString() ??
            'Erreur inconnue',
      );
    } catch (_) {
      return (delivery: null, error: 'Erreur inconnue');
    }
  }

  Future<MaterialDeliveryPagedResult> getMaterialDeliveries({
    required String usineId,
    String? rawMaterialId,
    String? clientName,
    String sortBy = 'createdAt',
    String sortOrder = 'desc',
    int skip = 0,
    int limit = 30,
  }) async {
    final queryParams = <String, String>{
      'usineId': usineId,
      'sortBy': sortBy,
      'sortOrder': sortOrder,
      'skip': '$skip',
      'limit': '$limit',
    };
    if (rawMaterialId != null) queryParams['rawMaterialId'] = rawMaterialId;
    if (clientName != null) queryParams['clientName'] = clientName;
    final uri = Uri.parse(
      '$baseUrl/material-deliveries',
    ).replace(queryParameters: queryParams);
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return MaterialDeliveryPagedResult.fromMap(jsonDecode(response.body));
    }
    return MaterialDeliveryPagedResult(
      totalCount: 0,
      data: [],
      limit: limit,
      skip: skip,
    );
  }

  /// Valide une livraison en attente : c'est ici que le stock de matière première est
  /// réellement déduit (FIFO si « par lot », CUMP si gestion globale).
  Future<String?> validateMaterialDelivery(String id) async {
    final response = await http.post(
      Uri.parse('$baseUrl/material-deliveries/$id/validate'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'performedBy': _performedBy}),
    );
    if (response.statusCode == 200) return null;
    try {
      return jsonDecode(response.body)['detail']?.toString() ??
          'Erreur inconnue';
    } catch (_) {
      return 'Erreur inconnue';
    }
  }

  /// Annule (ou rejette, si encore en attente) une livraison : si le stock avait déjà
  /// été déduit, il revient sur les lots d'où il venait (ou sur le stock global).
  Future<String?> cancelMaterialDelivery(String id, String reason) async {
    final response = await http.post(
      Uri.parse('$baseUrl/material-deliveries/$id/cancel'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'reason': reason, 'performedBy': _performedBy}),
    );
    if (response.statusCode == 200) return null;
    try {
      return jsonDecode(response.body)['detail']?.toString() ??
          'Erreur inconnue';
    } catch (_) {
      return 'Erreur inconnue';
    }
  }

  // ---- Usine Aliment : Statistiques & traçabilité ----

  Future<DashboardStats?> getUsineDashboard(String usineId) async {
    final uri = Uri.parse(
      '$baseUrl/stats/dashboard',
    ).replace(queryParameters: {'usineId': usineId});
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return DashboardStats.fromMap(jsonDecode(response.body));
    }
    return null;
  }

  Future<List<RoomConsumption>> getConsumptionByRoom(
    String usineId, {
    int? month,
    int? year,
  }) async {
    final queryParams = <String, String>{'usineId': usineId};
    if (month != null) queryParams['month'] = '$month';
    if (year != null) queryParams['year'] = '$year';
    final uri = Uri.parse(
      '$baseUrl/stats/consumption-by-room',
    ).replace(queryParameters: queryParams);
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return (data['rooms'] as List<dynamic>)
          .map((r) => RoomConsumption.fromMap(r))
          .toList();
    }
    return [];
  }

  Future<TraceResult?> traceLot(String lotNumber) async {
    final uri = Uri.parse(
      '$baseUrl/stats/trace',
    ).replace(queryParameters: {'lotNumber': lotNumber});
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return TraceResult.fromMap(jsonDecode(response.body));
    }
    return null;
  }

  Future<BudgetsStats?> getBudgets(
    String usineId, {
    int? month,
    int? year,
  }) async {
    final queryParams = <String, String>{'usineId': usineId};
    if (month != null) queryParams['month'] = '$month';
    if (year != null) queryParams['year'] = '$year';
    final uri = Uri.parse(
      '$baseUrl/stats/budgets',
    ).replace(queryParameters: queryParams);
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return BudgetsStats.fromMap(jsonDecode(response.body));
    }
    return null;
  }

  Future<void> setBudget({
    required String usineId,
    required String category,
    required int month,
    required int year,
    required double amountFcfa,
  }) async {
    await http.post(
      Uri.parse('$baseUrl/stats/budgets/config'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'usineId': usineId,
        'category': category,
        'month': month,
        'year': year,
        'amountFcfa': amountFcfa,
        'performedBy': _performedBy,
      }),
    );
  }

  Future<TrendsStats?> getTrends(
    String usineId, {
    String? rawMaterialId,
    String? formulaId,
  }) async {
    final queryParams = <String, String>{'usineId': usineId};
    if (rawMaterialId != null) queryParams['rawMaterialId'] = rawMaterialId;
    if (formulaId != null) queryParams['formulaId'] = formulaId;
    final uri = Uri.parse(
      '$baseUrl/stats/trends',
    ).replace(queryParameters: queryParams);
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return TrendsStats.fromMap(jsonDecode(response.body));
    }
    return null;
  }

  Future<DailyReport?> getDailyReport(String usineId, DateTime date) async {
    final dateStr =
        '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
    final uri = Uri.parse(
      '$baseUrl/stats/daily-report',
    ).replace(queryParameters: {'usineId': usineId, 'date': dateStr});
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return DailyReport.fromMap(jsonDecode(response.body));
    }
    return null;
  }

  /// usineId omis (null) = journal global, toutes usines confondues (vue admin) ; sinon
  /// journal d'une seule usine (vue depuis l'intérieur de cette usine).
  Future<AuditLogPagedResult> getUsineJournal({
    String? usineId,
    String? performedBy,
    String? type,
    String? action,
    DateTime? dateFrom,
    DateTime? dateTo,
    int skip = 0,
    int limit = 30,
  }) async {
    final queryParams = <String, String>{'skip': '$skip', 'limit': '$limit'};
    if (usineId != null) queryParams['usineId'] = usineId;
    if (performedBy != null) queryParams['performedBy'] = performedBy;
    if (type != null) queryParams['type'] = type;
    if (action != null) queryParams['action'] = action;
    if (dateFrom != null) {
      queryParams['dateFrom'] = dateFrom.toIso8601String().substring(0, 10);
    }
    if (dateTo != null) {
      queryParams['dateTo'] = dateTo.toIso8601String().substring(0, 10);
    }
    final uri = Uri.parse(
      '$baseUrl/audit-logs/usine',
    ).replace(queryParameters: queryParams);
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return AuditLogPagedResult.fromMap(jsonDecode(response.body));
    }
    return AuditLogPagedResult(
      totalCount: 0,
      data: [],
      limit: limit,
      skip: skip,
    );
  }

  /// Fusion (OR logique) des permissions de tous les postes d'un utilisateur pour une
  /// usine donnée (ou globalement si [usineId] est nul). Utile pour piloter l'affichage
  /// (masquage des coûts...) une fois connecté.
  Future<PostePermissions> getEffectivePermissions(
    String userId, {
    String? usineId,
  }) async {
    final queryParams = usineId != null ? {'usineId': usineId} : null;
    final uri = Uri.parse(
      '$baseUrl/poste-assignments/effective-permissions/$userId',
    ).replace(queryParameters: queryParams);
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return PostePermissions.fromMap(jsonDecode(response.body));
    }
    return const PostePermissions();
  }

  // Weighing Sessions
  Future<void> saveWeighingSession(WeighingSession session) async {
    try {
      final payload = jsonEncode(session.toMap());
      print("Sending WeighingSession payload: $payload");

      final response = await http
          .post(
            Uri.parse('$baseUrl/weighings'),
            headers: {'Content-Type': 'application/json'},
            body: payload,
          )
          .timeout(const Duration(seconds: 5));

      if (response.statusCode != 200 && response.statusCode != 201) {
        throw Exception("Serveur erreur: ${response.statusCode}");
      }
    } catch (e) {
      // Offline mode: save locally if server unreachable
      print("Mode Hors-Ligne: Sauvegarde locale de la pesée");
      final offlineSession = WeighingSession(
        userId: session.userId,
        lotId: session.lotId,
        lotNumber: session.lotNumber,
        operator: session.operator,
        farmName: session.farmName,
        roomName: session.roomName,
        sex: session.sex,
        lowerInterval: session.lowerInterval,
        upperInterval: session.upperInterval,
        age: session.age,
        weights: session.weights,
        timestamp: session.timestamp,
        homogeneity: session.homogeneity,
        isSync: false, // Mark as NOT synced
      );
      await SessionStorage.saveOfflineSession(offlineSession);
      throw Exception("OFFLINE_SAVED"); // Special error to notify UI
    }
  }

  Future<Map<String, dynamic>> checkDuplicateWeighing({
    required String farmName,
    required String roomName,
    required String sex,
    required String lotId,
    required int age,
  }) async {
    try {
      final queryParams = {
        'farmName': farmName,
        'roomName': roomName,
        'sex': sex,
        'lotId': lotId,
        'age': age.toString(),
      };
      final uri = Uri.parse(
        '$baseUrl/weighings/check-duplicate',
      ).replace(queryParameters: queryParams);
      final response = await http.get(uri).timeout(const Duration(seconds: 5));
      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      }
    } catch (e) {
      print("Erreur checkDuplicateWeighing: $e");
    }
    return {"exists": false};
  }

  Future<Map<String, dynamic>> getStatsSummary() async {
    try {
      final response = await http.get(
        Uri.parse('$baseUrl/weighings/stats/summary'),
      );
      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      }
    } catch (e) {
      print("Erreur getStatsSummary: $e");
    }
    return {};
  }

  Future<int> syncOfflineSessions() async {
    final offlineSessions = await SessionStorage.getOfflineSessions();
    if (offlineSessions.isEmpty) return 0;

    try {
      final response = await http.post(
        Uri.parse('$baseUrl/weighings/bulk'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode(offlineSessions.map((s) => s.toMap()).toList()),
      );

      if (response.statusCode == 200 || response.statusCode == 201) {
        final data = jsonDecode(response.body);
        await SessionStorage.clearOfflineSessions();
        return data['inserted_count'] ?? offlineSessions.length;
      }
    } catch (e) {
      print("Échec de la synchronisation: $e");
    }
    return 0;
  }

  Future<Map<String, dynamic>> getPaginatedWeighings({
    int skip = 0,
    int limit = 20,
    String? farmName,
    String? roomName,
    String? lotNumber,
    String? operator,
    String? sex,
    DateTime? startDate,
    DateTime? endDate,
    String sortBy = 'timestamp',
    String order = 'desc',
  }) async {
    try {
      final queryParams = {
        'skip': skip.toString(),
        'limit': limit.toString(),
        'sortBy': sortBy,
        'order': order,
        if (farmName != null && farmName.isNotEmpty) 'farmName': farmName,
        if (roomName != null && roomName.isNotEmpty) 'roomName': roomName,
        if (lotNumber != null && lotNumber.isNotEmpty) 'lotNumber': lotNumber,
        if (operator != null && operator.isNotEmpty) 'operator': operator,
        if (sex != null && sex.isNotEmpty) 'sex': sex,
        if (startDate != null) 'startDate': startDate.toIso8601String(),
        if (endDate != null) 'endDate': endDate.toIso8601String(),
      };

      final uri = Uri.parse(
        '$baseUrl/weighings/all',
      ).replace(queryParameters: queryParams);
      final response = await http.get(uri);

      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      }
    } catch (e) {
      print("Erreur getPaginatedWeighings: $e");
    }
    return {'total_count': 0, 'data': [], 'limit': limit, 'skip': skip};
  }

  Future<Map<String, dynamic>> getLatestAnalysis({
    required String farmName,
    required String roomName,
    required String sex,
    String? lotNumber,
  }) async {
    try {
      final queryParams = {
        'farmName': farmName,
        'roomName': roomName,
        'sex': sex,
        if (lotNumber != null) 'lotNumber': lotNumber,
      };
      final uri = Uri.parse(
        '$baseUrl/weighings/analysis/latest',
      ).replace(queryParameters: queryParams);

      print("🔍 API CALL (Latest): $uri");

      final response = await http.get(uri);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        print("✅ API RESPONSE (Latest): ${data.keys}");
        return data;
      } else {
        print(
          "❌ API ERROR (Latest): ${response.statusCode} - ${response.body}",
        );
      }
    } catch (e) {
      print("Erreur getLatestAnalysis: $e");
    }
    return {};
  }

  Future<Map<String, dynamic>> getHomogeneityAnalysis(
    String? farmName, {
    String? startDate,
    String? endDate,
    String? lotNumber,
    String? sex,
  }) async {
    try {
      final queryParams = {
        if (farmName != null) 'farmName': farmName,
        if (startDate != null) 'startDate': startDate,
        if (endDate != null) 'endDate': endDate,
        if (lotNumber != null) 'lotNumber': lotNumber,
        if (sex != null) 'sex': sex,
      };
      final uri = Uri.parse(
        '$baseUrl/weighings/analysis/homogeneity',
      ).replace(queryParameters: queryParams);

      print("🔍 API CALL (Homogeneity): $uri");

      final response = await http.get(uri);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        print("✅ API RESPONSE (Homogeneity): ${data.keys}");
        return data;
      } else {
        print(
          "❌ API ERROR (Homogeneity): ${response.statusCode} - ${response.body}",
        );
      }
    } catch (e) {
      print("Erreur getHomogeneityAnalysis: $e");
    }
    return {};
  }

  Future<Map<String, dynamic>> getClusteringAnalysis(String farmName) async {
    try {
      final uri = Uri.parse(
        '$baseUrl/weighings/analysis/clustering',
      ).replace(queryParameters: {'farmName': farmName});
      final response = await http.get(uri);

      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      }
    } catch (e) {
      print("Erreur getClusteringAnalysis: $e");
    }
    return {};
  }

  Future<List<dynamic>> getRoomHomogeneityHistory(
    String farmName,
    String roomName,
    String sex, {
    String? lotNumber,
  }) async {
    try {
      final queryParams = {
        'farmName': farmName,
        'roomName': roomName,
        'sex': sex,
        if (lotNumber != null) 'lotNumber': lotNumber,
      };
      final uri = Uri.parse(
        '$baseUrl/weighings/analysis/homogeneity',
      ).replace(queryParameters: queryParams);

      print("🔍 API CALL (History): $uri");

      final response = await http.get(uri);

      if (response.statusCode == 200) {
        final Map<String, dynamic> data = jsonDecode(response.body);
        print("✅ API RESPONSE (History): ${data.keys}");

        // Format: "Room - Sex (Lot: Number)"
        String keyWithLot = '$roomName - $sex (Lot: $lotNumber)';
        String keySimple = '$roomName - $sex';

        if (data.containsKey(keyWithLot)) {
          return List<dynamic>.from(data[keyWithLot]);
        } else if (data.containsKey(keySimple)) {
          return List<dynamic>.from(data[keySimple]);
        }

        // Fallback: search for any key containing the room and sex
        for (var k in data.keys) {
          if (k.contains(roomName) && k.contains(sex)) {
            if (lotNumber == null || k.contains(lotNumber)) {
              return List<dynamic>.from(data[k]);
            }
          }
        }
      } else {
        print(
          "❌ API ERROR (History): ${response.statusCode} - ${response.body}",
        );
      }
    } catch (e) {
      print("Erreur getRoomHomogeneityHistory: $e");
    }
    return [];
  }

  Future<Map<String, dynamic>> getPredictiveClustering(
    String weighingId, {
    String? sex,
  }) async {
    try {
      final queryParams = {
        'weighingId': weighingId,
        if (sex != null) 'sex': sex,
      };
      final uri = Uri.parse(
        '$baseUrl/weighings/predict/clustering',
      ).replace(queryParameters: queryParams);
      final response = await http.get(uri);

      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      }
    } catch (e) {
      print("Erreur getPredictiveClustering: $e");
    }
    return {};
  }

  Future<Map<String, dynamic>> simulateMove({
    required String farmName,
    required String sourceRoom,
    required String targetRoom,
    required String sex,
    required String lotNumber,
    required int clusterId,
  }) async {
    try {
      final queryParams = {
        'farmName': farmName,
        'sourceRoom': sourceRoom,
        'targetRoom': targetRoom,
        'sex': sex,
        'lotNumber': lotNumber,
        'clusterId': clusterId.toString(),
      };
      final uri = Uri.parse(
        '$baseUrl/weighings/predict/simulate-move',
      ).replace(queryParameters: queryParams);
      final response = await http.post(uri);

      return jsonDecode(response.body);
    } catch (e) {
      print("Erreur simulateMove: $e");
    }
    return {'error': 'Erreur de connexion au serveur'};
  }

  // Audit Logs
  Future<List<AuditLog>> getAuditLogs() async {
    final response = await http.get(Uri.parse('$baseUrl/audit-logs'));
    if (response.statusCode == 200) {
      final List<dynamic> data = jsonDecode(response.body);
      return data.map((l) => AuditLog.fromMap(l)).toList();
    }
    return [];
  }

  // Weight Standards
  Future<List<WeightStandard>> getWeightStandards(String sex) async {
    try {
      final endpoint =
          sex.toLowerCase() == 'mâle' || sex.toLowerCase() == 'male'
          ? '/standards/weight-evolution/male'
          : '/standards/weight-evolution/female';

      final response = await http.get(Uri.parse('$baseUrl$endpoint'));

      if (response.statusCode == 200) {
        final List<dynamic> data = jsonDecode(response.body);
        return data.map((s) => WeightStandard.fromJson(s)).toList();
      }
    } catch (e) {
      print("Erreur getWeightStandards: $e");
    }
    return [];
  }

  // Actual Weight Evolution
  Future<List<WeightHistoryEntry>> getWeightEvolution({
    required String farmName,
    required String roomName,
    required String sex,
    String? lotNumber,
  }) async {
    try {
      final queryParams = {
        'farmName': farmName,
        'roomName': roomName,
        'sex': sex,
        if (lotNumber != null) 'lotNumber': lotNumber,
      };
      final uri = Uri.parse(
        '$baseUrl/weighings/analysis/weight-evolution',
      ).replace(queryParameters: queryParams);

      final response = await http.get(uri);

      if (response.statusCode == 200) {
        final Map<String, dynamic> data = jsonDecode(response.body);
        if (data.containsKey('history')) {
          final List<dynamic> history = data['history'];
          return history.map((e) => WeightHistoryEntry.fromJson(e)).toList();
        }
      }
    } catch (e) {
      print("Erreur getWeightEvolution: $e");
    }
    return [];
  }

  // Rapport hebdomadaire (WhatsApp) : regroupement par salle/sexe, calculs faits côté backend
  Future<WeeklyReport?> getWeeklyReport({
    required String farmName,
    required String lotNumber,
    int? week,
  }) async {
    try {
      final queryParams = {
        'farmName': farmName,
        'lotNumber': lotNumber,
        if (week != null) 'week': week.toString(),
      };
      final uri = Uri.parse(
        '$baseUrl/weighings/reports/weekly-summary',
      ).replace(queryParameters: queryParams);
      final response = await http.get(uri);

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        if (data is Map<String, dynamic> && data.containsKey('error')) {
          throw Exception(data['error']);
        }
        return WeeklyReport.fromJson(data);
      }
    } catch (e) {
      print("Erreur getWeeklyReport: $e");
      rethrow;
    }
    return null;
  }

  // ============================================================================
  // Module Rapport Journalier (côté ferme) : réception d'aliments, effectifs de
  // départ, rapport quotidien (rédacteur/validateur), référentiels, notifications.
  // Même style que les sections Usine Aliment ci-dessus, mais "performedBy" reprend
  // ici le compte ferme connecté (_performedBy plus haut est réservé à currentUsineUser).
  // ============================================================================

  String get _redacteurName => currentUser?.name ?? 'Utilisateur';

  // ---- Réception d'aliments (prolonge /deliveries) ----

  Future<List<Delivery>> getFarmPendingDeliveries(String farmName) async {
    final uri = Uri.parse(
      '$baseUrl/deliveries/farm-pending',
    ).replace(queryParameters: {'farmName': farmName});
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return (jsonDecode(response.body) as List<dynamic>)
          .map((d) => Delivery.fromMap(d as Map<String, dynamic>))
          .toList();
    }
    return [];
  }

  /// Nombre de réceptions en attente — pour la bulle de notification (accueil rédacteur avec
  /// farmName, tableau de bord admin sans farmName = toutes fermes confondues).
  Future<int> getPendingReceptionsCount({String? farmName}) async {
    final uri = Uri.parse('$baseUrl/deliveries/farm-pending/count').replace(
      queryParameters: farmName != null ? {'farmName': farmName} : null,
    );
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return (jsonDecode(response.body)['count'] as num?)?.toInt() ?? 0;
    }
    return 0;
  }

  Future<DeliveryPagedResult> getFarmAckHistory(String farmName, {int skip = 0, int limit = 30}) async {
    final uri = Uri.parse(
      '$baseUrl/deliveries/farm-history',
    ).replace(queryParameters: {'farmName': farmName, 'skip': '$skip', 'limit': '$limit'});
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return DeliveryPagedResult.fromMap(jsonDecode(response.body));
    }
    return DeliveryPagedResult(totalCount: 0, data: [], limit: limit, skip: skip);
  }

  Future<({Delivery? delivery, String? error})> acknowledgeDeliveryReceipt(
    String id, {
    double? receivedQuantity,
    String? note,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/deliveries/$id/farm-ack'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'receivedQuantity': receivedQuantity,
        'note': note,
        'performedBy': _redacteurName,
      }),
    );
    if (response.statusCode == 200) {
      return (delivery: Delivery.fromMap(jsonDecode(response.body)), error: null);
    }
    try {
      return (
        delivery: null,
        error: jsonDecode(response.body)['detail']?.toString() ?? 'Erreur inconnue',
      );
    } catch (_) {
      return (delivery: null, error: 'Erreur inconnue');
    }
  }

  // ---- Effectifs de départ d'un lot (admin) ----

  Future<LotHeadcount?> getLotHeadcount(String farmName, String lotNumber) async {
    final uri = Uri.parse('$baseUrl/lot-headcounts').replace(
      queryParameters: {'farmName': farmName, 'lotNumber': lotNumber},
    );
    final response = await http.get(uri);
    if (response.statusCode == 200 && response.body != 'null') {
      final data = jsonDecode(response.body);
      if (data == null) return null;
      return LotHeadcount.fromMap(data);
    }
    return null;
  }

  Future<({LotHeadcount? headcount, String? error})> upsertLotHeadcount(
    LotHeadcount headcount,
  ) async {
    final response = await http.put(
      Uri.parse('$baseUrl/lot-headcounts'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(headcount.toCreateMap(performedBy: _redacteurName)),
    );
    if (response.statusCode == 200) {
      return (headcount: LotHeadcount.fromMap(jsonDecode(response.body)), error: null);
    }
    try {
      return (
        headcount: null,
        error: jsonDecode(response.body)['detail']?.toString() ?? 'Erreur inconnue',
      );
    } catch (_) {
      return (headcount: null, error: 'Erreur inconnue');
    }
  }

  Future<LotHeadcountHistoryPagedResult> getLotHeadcountHistory(
    String farmName,
    String lotNumber, {
    int skip = 0,
    int limit = 20,
  }) async {
    final uri = Uri.parse('$baseUrl/lot-headcounts/history').replace(
      queryParameters: {'farmName': farmName, 'lotNumber': lotNumber, 'skip': '$skip', 'limit': '$limit'},
    );
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return LotHeadcountHistoryPagedResult.fromMap(jsonDecode(response.body));
    }
    return LotHeadcountHistoryPagedResult(data: []);
  }

  // ---- Stock d'œufs de départ d'un lot, par salle (admin) ----

  Future<LotEggStock?> getLotEggStock(String farmName, String lotNumber) async {
    final uri = Uri.parse('$baseUrl/lot-egg-stocks').replace(
      queryParameters: {'farmName': farmName, 'lotNumber': lotNumber},
    );
    final response = await http.get(uri);
    if (response.statusCode == 200 && response.body != 'null') {
      final data = jsonDecode(response.body);
      if (data == null) return null;
      return LotEggStock.fromMap(data);
    }
    return null;
  }

  Future<({LotEggStock? eggStock, String? error})> upsertLotEggStock(
    LotEggStock eggStock,
  ) async {
    final response = await http.put(
      Uri.parse('$baseUrl/lot-egg-stocks'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(eggStock.toCreateMap(performedBy: _redacteurName)),
    );
    if (response.statusCode == 200) {
      return (eggStock: LotEggStock.fromMap(jsonDecode(response.body)), error: null);
    }
    try {
      return (
        eggStock: null,
        error: jsonDecode(response.body)['detail']?.toString() ?? 'Erreur inconnue',
      );
    } catch (_) {
      return (eggStock: null, error: 'Erreur inconnue');
    }
  }

  Future<LotEggStockHistoryPagedResult> getLotEggStockHistory(
    String farmName,
    String lotNumber, {
    int skip = 0,
    int limit = 20,
  }) async {
    final uri = Uri.parse('$baseUrl/lot-egg-stocks/history').replace(
      queryParameters: {'farmName': farmName, 'lotNumber': lotNumber, 'skip': '$skip', 'limit': '$limit'},
    );
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return LotEggStockHistoryPagedResult.fromMap(jsonDecode(response.body));
    }
    return LotEggStockHistoryPagedResult(data: []);
  }

  // ---- Aliments de départ d'une ferme (admin) — jamais lié à un lot de sujets ----

  Future<FarmFeedStock?> getFarmFeedStock(String farmName) async {
    final uri = Uri.parse('$baseUrl/farm-feed-stocks').replace(
      queryParameters: {'farmName': farmName},
    );
    final response = await http.get(uri);
    if (response.statusCode == 200 && response.body != 'null') {
      final data = jsonDecode(response.body);
      if (data == null) return null;
      return FarmFeedStock.fromMap(data);
    }
    return null;
  }

  Future<({FarmFeedStock? feedStock, String? error})> upsertFarmFeedStock(
    FarmFeedStock feedStock,
  ) async {
    final response = await http.put(
      Uri.parse('$baseUrl/farm-feed-stocks'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(feedStock.toCreateMap(performedBy: _redacteurName)),
    );
    if (response.statusCode == 200) {
      return (feedStock: FarmFeedStock.fromMap(jsonDecode(response.body)), error: null);
    }
    try {
      return (
        feedStock: null,
        error: jsonDecode(response.body)['detail']?.toString() ?? 'Erreur inconnue',
      );
    } catch (_) {
      return (feedStock: null, error: 'Erreur inconnue');
    }
  }

  Future<FarmFeedStockHistoryPagedResult> getFarmFeedStockHistory(
    String farmName, {
    int skip = 0,
    int limit = 20,
  }) async {
    final uri = Uri.parse('$baseUrl/farm-feed-stocks/history').replace(
      queryParameters: {'farmName': farmName, 'skip': '$skip', 'limit': '$limit'},
    );
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return FarmFeedStockHistoryPagedResult.fromMap(jsonDecode(response.body));
    }
    return FarmFeedStockHistoryPagedResult(data: []);
  }

  // ---- Rapport journalier (rédacteur/validateur) ----

  Future<FarmDailyReport?> getOrCreateTodayReport({
    required String farmId,
    required String date,
  }) async {
    final uri = Uri.parse('$baseUrl/daily-reports/today').replace(
      queryParameters: {'farmId': farmId, 'date': date},
    );
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return FarmDailyReport.fromMap(jsonDecode(response.body));
    }
    return null;
  }

  Future<({FarmDailyReport? report, String? error})> patchDailyReport(
    String id, {
    List<RoomConsumptionEntry>? consumptionByRoom,
    List<RoomHeadcount>? mortalityByRoom,
    SexCount? clinicMortality,
    List<RoomTransferEntry>? transfers,
    List<RoomExitEntry>? exits,
    List<RoomProduction>? production,
    double? waterLiters,
    List<TreatmentEntry>? treatments,
    List<StaffStatusEntry>? staffStatuses,
    List<VisitEntry>? visits,
    String? observation,
  }) async {
    final body = <String, dynamic>{'performedBy': _redacteurName};
    if (visits != null) body['visits'] = visits.map((v) => v.toMap()).toList();
    if (consumptionByRoom != null) {
      body['consumptionByRoom'] = consumptionByRoom.map((c) => c.toMap()).toList();
    }
    if (mortalityByRoom != null) {
      body['mortalityByRoom'] = mortalityByRoom.map((m) => m.toMap()).toList();
    }
    if (clinicMortality != null) body['clinicMortality'] = clinicMortality.toMap();
    if (transfers != null) body['transfers'] = transfers.map((t) => t.toMap()).toList();
    if (exits != null) body['exits'] = exits.map((e) => e.toMap()).toList();
    if (production != null) body['production'] = production.map((p) => p.toMap()).toList();
    if (waterLiters != null) body['waterLiters'] = waterLiters;
    if (treatments != null) body['treatments'] = treatments.map((t) => t.toMap()).toList();
    if (staffStatuses != null) {
      body['staffStatuses'] = staffStatuses.map((s) => s.toMap()).toList();
    }
    if (observation != null) body['observation'] = observation;

    final response = await http.patch(
      Uri.parse('$baseUrl/daily-reports/$id'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(body),
    );
    if (response.statusCode == 200) {
      return (report: FarmDailyReport.fromMap(jsonDecode(response.body)), error: null);
    }
    try {
      return (
        report: null,
        error: jsonDecode(response.body)['detail']?.toString() ?? 'Erreur inconnue',
      );
    } catch (_) {
      return (report: null, error: 'Erreur inconnue');
    }
  }

  Future<({FarmDailyReport? report, String? error})> submitDailyReport(String id) async {
    final response = await http.post(
      Uri.parse('$baseUrl/daily-reports/$id/submit'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'performedBy': _redacteurName}),
    );
    if (response.statusCode == 200) {
      return (report: FarmDailyReport.fromMap(jsonDecode(response.body)), error: null);
    }
    try {
      return (
        report: null,
        error: jsonDecode(response.body)['detail']?.toString() ?? 'Erreur inconnue',
      );
    } catch (_) {
      return (report: null, error: 'Erreur inconnue');
    }
  }

  Future<FarmReportOverview> getDailyReportsOverview(String date) async {
    final uri = Uri.parse(
      '$baseUrl/daily-reports',
    ).replace(queryParameters: {'date': date});
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return FarmReportOverview.fromMap(jsonDecode(response.body));
    }
    return FarmReportOverview(date: date, farms: []);
  }

  /// Rappel manuel ciblé sur une ferme (bouton "Relancer" du tableau de suivi validateur).
  Future<String?> remindFarm(String farmId, {String? date}) async {
    final uri = Uri.parse('$baseUrl/daily-reports/$farmId/remind').replace(
      queryParameters: date != null ? {'date': date} : null,
    );
    final response = await http.post(uri);
    if (response.statusCode == 200) return null;
    try {
      return jsonDecode(response.body)['detail']?.toString() ?? 'Erreur inconnue';
    } catch (_) {
      return 'Erreur inconnue';
    }
  }

  Future<CurrentHeadcount> getCurrentHeadcount(String farmName) async {
    final uri = Uri.parse('$baseUrl/daily-reports/current-headcount').replace(
      queryParameters: {'farmName': farmName},
    );
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return CurrentHeadcount.fromMap(jsonDecode(response.body));
    }
    return CurrentHeadcount(farmName: farmName);
  }

  Future<CurrentEggStock> getCurrentEggStock(String farmName) async {
    final uri = Uri.parse('$baseUrl/daily-reports/current-egg-stock').replace(
      queryParameters: {'farmName': farmName},
    );
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return CurrentEggStock.fromMap(jsonDecode(response.body));
    }
    return CurrentEggStock(farmName: farmName);
  }

  // ---- Couvoirs (référentiel admin) ----

  Future<List<Hatchery>> getHatcheries({bool activeOnly = false}) async {
    final uri = Uri.parse('$baseUrl/hatcheries').replace(
      queryParameters: activeOnly ? {'activeOnly': 'true'} : null,
    );
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return (jsonDecode(response.body) as List<dynamic>)
          .map((h) => Hatchery.fromMap(h as Map<String, dynamic>))
          .toList();
    }
    return [];
  }

  Future<({Hatchery? hatchery, String? error})> createHatchery(Hatchery hatchery) async {
    final response = await http.post(
      Uri.parse('$baseUrl/hatcheries'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(hatchery.toMap()),
    );
    if (response.statusCode == 201 || response.statusCode == 200) {
      return (hatchery: Hatchery.fromMap(jsonDecode(response.body)), error: null);
    }
    try {
      return (hatchery: null, error: jsonDecode(response.body)['detail']?.toString() ?? 'Erreur inconnue');
    } catch (_) {
      return (hatchery: null, error: 'Erreur inconnue');
    }
  }

  Future<({Hatchery? hatchery, String? error})> updateHatchery(String id, Hatchery hatchery) async {
    final response = await http.put(
      Uri.parse('$baseUrl/hatcheries/$id'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(hatchery.toMap()),
    );
    if (response.statusCode == 200) {
      return (hatchery: Hatchery.fromMap(jsonDecode(response.body)), error: null);
    }
    try {
      return (hatchery: null, error: jsonDecode(response.body)['detail']?.toString() ?? 'Erreur inconnue');
    } catch (_) {
      return (hatchery: null, error: 'Erreur inconnue');
    }
  }

  Future<String?> deleteHatchery(String id) async {
    final response = await http.delete(Uri.parse('$baseUrl/hatcheries/$id'));
    if (response.statusCode == 200) return null;
    try {
      return jsonDecode(response.body)['detail']?.toString() ?? 'Erreur inconnue';
    } catch (_) {
      return 'Erreur inconnue';
    }
  }

  // ---- Expéditions d'œufs vers un couvoir — diminue le stock actuel (OAC), jamais le cumul ----

  /// `counts` : quantité par catégorie ('oac'|'po'|'dj'|'cas'|'sal') — peut en renseigner
  /// plusieurs à la fois pour une même expédition (ex. {'oac': 50, 'po': 30}). Les entrées à 0
  /// ou absentes sont simplement omises.
  Future<({EggShipment? shipment, String? error})> createEggShipment({
    required String farmName,
    required String hatcheryId,
    required String hatcheryName,
    required Map<String, int> counts,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/egg-shipments'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'farmName': farmName,
        'hatcheryId': hatcheryId,
        'hatcheryName': hatcheryName,
        for (final entry in counts.entries)
          if (entry.value > 0) eggTypeCountFields[entry.key]!: entry.value,
        'performedBy': _redacteurName,
      }),
    );
    if (response.statusCode == 200) {
      return (shipment: EggShipment.fromMap(jsonDecode(response.body)), error: null);
    }
    try {
      return (shipment: null, error: jsonDecode(response.body)['detail']?.toString() ?? 'Erreur inconnue');
    } catch (_) {
      return (shipment: null, error: 'Erreur inconnue');
    }
  }

  Future<EggShipmentPagedResult> getEggShipments({
    String? farmName,
    String? status,
    String? validatedBy,
    int skip = 0,
    int limit = 20,
  }) async {
    final uri = Uri.parse('$baseUrl/egg-shipments').replace(
      queryParameters: {
        if (farmName != null) 'farmName': farmName,
        if (status != null) 'status': status,
        if (validatedBy != null) 'validatedBy': validatedBy,
        'skip': '$skip',
        'limit': '$limit',
      },
    );
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return EggShipmentPagedResult.fromMap(jsonDecode(response.body));
    }
    return EggShipmentPagedResult(data: []);
  }

  // Pas de farmName = toutes fermes confondues (bulle de notification admin).
  Future<int> getPendingEggShipmentsCount({String? farmName}) async {
    final uri = Uri.parse('$baseUrl/egg-shipments/pending-count').replace(
      queryParameters: farmName != null ? {'farmName': farmName} : null,
    );
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return (jsonDecode(response.body)['count'] as num?)?.toInt() ?? 0;
    }
    return 0;
  }

  /// `costPerEgg` : coût de revient par œuf (FCFA), PAR CATÉGORIE — ex. {'oac': 25, 'po': 10} —
  /// une clé par catégorie présente dans l'expédition (OAC/PO/DJ/CAS/SAL n'ont pas la même
  /// valeur, jamais un prix unique appliqué à tout le mélange).
  Future<({EggShipment? shipment, String? error})> validateEggShipment(
    String id, {
    Map<String, double>? costPerEgg,
    double? indirectCosts,
    String? motif,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/egg-shipments/$id/validate'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'performedBy': _redacteurName,
        if (costPerEgg != null) 'costPerEgg': costPerEgg,
        if (indirectCosts != null) 'indirectCosts': indirectCosts,
        if (motif != null) 'motif': motif,
      }),
    );
    if (response.statusCode == 200) {
      return (shipment: EggShipment.fromMap(jsonDecode(response.body)), error: null);
    }
    try {
      return (shipment: null, error: jsonDecode(response.body)['detail']?.toString() ?? 'Erreur inconnue');
    } catch (_) {
      return (shipment: null, error: 'Erreur inconnue');
    }
  }

  Future<({EggShipment? shipment, String? error})> rejectEggShipment(String id, String reason) async {
    final response = await http.post(
      Uri.parse('$baseUrl/egg-shipments/$id/reject'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'reason': reason, 'performedBy': _redacteurName}),
    );
    if (response.statusCode == 200) {
      return (shipment: EggShipment.fromMap(jsonDecode(response.body)), error: null);
    }
    try {
      return (shipment: null, error: jsonDecode(response.body)['detail']?.toString() ?? 'Erreur inconnue');
    } catch (_) {
      return (shipment: null, error: 'Erreur inconnue');
    }
  }

  // ---- Inventaire (correction du stock aliment/œufs, voir routers/inventory_requests.py) ----

  /// autoValidate=true : réservé à l'admin, applique la correction dans le même appel (aucune
  /// étape d'attente). Le rédacteur laisse autoValidate à false : la demande reste
  /// "en_attente_validation" tant que l'admin ne l'a pas traitée.
  Future<({InventoryRequest? request, String? error})> createInventoryRequest({
    required String farmName,
    required String type, // 'aliment' | 'oeufs'
    List<FeedStartingQuantity> feedQuantities = const [],
    int oac = 0,
    int po = 0,
    int dj = 0,
    int cas = 0,
    int sal = 0,
    String? note,
    bool autoValidate = false,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/inventory-requests'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'farmName': farmName,
        'type': type,
        'feedQuantities': feedQuantities.map((q) => q.toMap()).toList(),
        'oac': oac,
        'po': po,
        'dj': dj,
        'cas': cas,
        'sal': sal,
        if (note != null) 'note': note,
        'performedBy': _redacteurName,
        'autoValidate': autoValidate,
      }),
    );
    if (response.statusCode == 200) {
      return (request: InventoryRequest.fromMap(jsonDecode(response.body)), error: null);
    }
    try {
      return (request: null, error: jsonDecode(response.body)['detail']?.toString() ?? 'Erreur inconnue');
    } catch (_) {
      return (request: null, error: 'Erreur inconnue');
    }
  }

  Future<InventoryRequestPagedResult> getInventoryRequests({
    String? farmName,
    String? type,
    String? status,
    int skip = 0,
    int limit = 20,
  }) async {
    final uri = Uri.parse('$baseUrl/inventory-requests').replace(
      queryParameters: {
        if (farmName != null) 'farmName': farmName,
        if (type != null) 'type': type,
        if (status != null) 'status': status,
        'skip': '$skip',
        'limit': '$limit',
      },
    );
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return InventoryRequestPagedResult.fromMap(jsonDecode(response.body));
    }
    return InventoryRequestPagedResult(data: []);
  }

  // Pas de farmName = toutes fermes confondues (bulle de notification admin).
  Future<int> getPendingInventoryRequestsCount({String? farmName}) async {
    final uri = Uri.parse('$baseUrl/inventory-requests/pending-count').replace(
      queryParameters: farmName != null ? {'farmName': farmName} : null,
    );
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return (jsonDecode(response.body)['count'] as num?)?.toInt() ?? 0;
    }
    return 0;
  }

  Future<({InventoryRequest? request, String? error})> validateInventoryRequest(String id) async {
    final response = await http.post(
      Uri.parse('$baseUrl/inventory-requests/$id/validate'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'performedBy': _redacteurName}),
    );
    if (response.statusCode == 200) {
      return (request: InventoryRequest.fromMap(jsonDecode(response.body)), error: null);
    }
    try {
      return (request: null, error: jsonDecode(response.body)['detail']?.toString() ?? 'Erreur inconnue');
    } catch (_) {
      return (request: null, error: 'Erreur inconnue');
    }
  }

  Future<({InventoryRequest? request, String? error})> rejectInventoryRequest(String id, String reason) async {
    final response = await http.post(
      Uri.parse('$baseUrl/inventory-requests/$id/reject'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'reason': reason, 'performedBy': _redacteurName}),
    );
    if (response.statusCode == 200) {
      return (request: InventoryRequest.fromMap(jsonDecode(response.body)), error: null);
    }
    try {
      return (request: null, error: jsonDecode(response.body)['detail']?.toString() ?? 'Erreur inconnue');
    } catch (_) {
      return (request: null, error: 'Erreur inconnue');
    }
  }

  Future<({FarmDailyReport? report, String? error})> validateDailyReport(String id) async {
    final response = await http.post(
      Uri.parse('$baseUrl/daily-reports/$id/validate'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({'performedBy': _redacteurName}),
    );
    if (response.statusCode == 200) {
      return (report: FarmDailyReport.fromMap(jsonDecode(response.body)), error: null);
    }
    try {
      return (
        report: null,
        error: jsonDecode(response.body)['detail']?.toString() ?? 'Erreur inconnue',
      );
    } catch (_) {
      return (report: null, error: 'Erreur inconnue');
    }
  }

  Future<({FarmDailyReport? report, String? error})> rejectDailyReport(
    String id,
    String reason, {
    List<RejectionFlag> flags = const [],
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/daily-reports/$id/reject'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'reason': reason,
        'flags': flags.map((f) => f.toMap()).toList(),
        'performedBy': _redacteurName,
      }),
    );
    if (response.statusCode == 200) {
      return (report: FarmDailyReport.fromMap(jsonDecode(response.body)), error: null);
    }
    try {
      return (
        report: null,
        error: jsonDecode(response.body)['detail']?.toString() ?? 'Erreur inconnue',
      );
    } catch (_) {
      return (report: null, error: 'Erreur inconnue');
    }
  }

  // ---- Cumul œufs (admin uniquement) — DISTINCT du stock actuel : un compteur manuel qui ne
  // bouge jamais avec la ponte du rapport journalier. Chaque ajout ADDITIONNE au cumul déjà
  // existant. Le cumul ALIMENT, lui, est AUTOMATIQUE (consommation cumulée par salle/sexe,
  // incrémentée par les rapports validés) — les méthodes /feed ci-dessous ne gèrent que sa
  // VALEUR DE DÉPART, lot-scopée comme le stock d'œufs de départ. ----

  Future<LotFeedCumul?> getLotFeedCumul(String farmName, String lotNumber) async {
    final uri = Uri.parse('$baseUrl/cumuls/feed').replace(
      queryParameters: {'farmName': farmName, 'lotNumber': lotNumber},
    );
    final response = await http.get(uri);
    if (response.statusCode == 200 && response.body != 'null') {
      final data = jsonDecode(response.body);
      if (data == null) return null;
      return LotFeedCumul.fromMap(data);
    }
    return null;
  }

  Future<({LotFeedCumul? cumul, String? error})> addLotFeedCumul({
    required String farmName,
    required String lotNumber,
    required String roomName,
    required String formulaId,
    required String formulaName,
    double femaleKg = 0,
    double maleKg = 0,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/cumuls/feed/add'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'farmName': farmName,
        'lotNumber': lotNumber,
        'roomName': roomName,
        'formulaId': formulaId,
        'formulaName': formulaName,
        'femaleKg': femaleKg,
        'maleKg': maleKg,
        'performedBy': _redacteurName,
      }),
    );
    if (response.statusCode == 200) {
      return (cumul: LotFeedCumul.fromMap(jsonDecode(response.body)), error: null);
    }
    try {
      return (cumul: null, error: jsonDecode(response.body)['detail']?.toString() ?? 'Erreur inconnue');
    } catch (_) {
      return (cumul: null, error: 'Erreur inconnue');
    }
  }

  Future<LotFeedCumulHistoryPagedResult> getLotFeedCumulHistory(
    String farmName,
    String lotNumber, {
    int skip = 0,
    int limit = 20,
  }) async {
    final uri = Uri.parse('$baseUrl/cumuls/feed/history').replace(
      queryParameters: {'farmName': farmName, 'lotNumber': lotNumber, 'skip': '$skip', 'limit': '$limit'},
    );
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return LotFeedCumulHistoryPagedResult.fromMap(jsonDecode(response.body));
    }
    return LotFeedCumulHistoryPagedResult(data: []);
  }

  Future<LotEggCumul?> getLotEggCumul(String farmName, String lotNumber) async {
    final uri = Uri.parse('$baseUrl/cumuls/eggs').replace(
      queryParameters: {'farmName': farmName, 'lotNumber': lotNumber},
    );
    final response = await http.get(uri);
    if (response.statusCode == 200 && response.body != 'null') {
      final data = jsonDecode(response.body);
      if (data == null) return null;
      return LotEggCumul.fromMap(data);
    }
    return null;
  }

  Future<({LotEggCumul? cumul, String? error})> addLotEggCumul({
    required String farmName,
    required String lotNumber,
    required String roomName,
    int oac = 0,
    int po = 0,
    int dj = 0,
    int cas = 0,
    int sal = 0,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/cumuls/eggs/add'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'farmName': farmName,
        'lotNumber': lotNumber,
        'roomName': roomName,
        'oac': oac,
        'po': po,
        'dj': dj,
        'cas': cas,
        'sal': sal,
        'performedBy': _redacteurName,
      }),
    );
    if (response.statusCode == 200) {
      return (cumul: LotEggCumul.fromMap(jsonDecode(response.body)), error: null);
    }
    try {
      return (cumul: null, error: jsonDecode(response.body)['detail']?.toString() ?? 'Erreur inconnue');
    } catch (_) {
      return (cumul: null, error: 'Erreur inconnue');
    }
  }

  Future<LotEggCumulHistoryPagedResult> getLotEggCumulHistory(
    String farmName,
    String lotNumber, {
    int skip = 0,
    int limit = 20,
  }) async {
    final uri = Uri.parse('$baseUrl/cumuls/eggs/history').replace(
      queryParameters: {'farmName': farmName, 'lotNumber': lotNumber, 'skip': '$skip', 'limit': '$limit'},
    );
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return LotEggCumulHistoryPagedResult.fromMap(jsonDecode(response.body));
    }
    return LotEggCumulHistoryPagedResult(data: []);
  }

  Future<LotMortalityCumul?> getLotMortalityCumul(String farmName, String lotNumber) async {
    final uri = Uri.parse('$baseUrl/cumuls/mortality').replace(
      queryParameters: {'farmName': farmName, 'lotNumber': lotNumber},
    );
    final response = await http.get(uri);
    if (response.statusCode == 200 && response.body != 'null') {
      final data = jsonDecode(response.body);
      if (data == null) return null;
      return LotMortalityCumul.fromMap(data);
    }
    return null;
  }

  Future<({LotMortalityCumul? cumul, String? error})> addLotMortalityCumul({
    required String farmName,
    required String lotNumber,
    required String roomName,
    int femaleCount = 0,
    int maleCount = 0,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/cumuls/mortality/add'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'farmName': farmName,
        'lotNumber': lotNumber,
        'roomName': roomName,
        'femaleCount': femaleCount,
        'maleCount': maleCount,
        'performedBy': _redacteurName,
      }),
    );
    if (response.statusCode == 200) {
      return (cumul: LotMortalityCumul.fromMap(jsonDecode(response.body)), error: null);
    }
    try {
      return (cumul: null, error: jsonDecode(response.body)['detail']?.toString() ?? 'Erreur inconnue');
    } catch (_) {
      return (cumul: null, error: 'Erreur inconnue');
    }
  }

  Future<LotMortalityCumulHistoryPagedResult> getLotMortalityCumulHistory(
    String farmName,
    String lotNumber, {
    int skip = 0,
    int limit = 20,
  }) async {
    final uri = Uri.parse('$baseUrl/cumuls/mortality/history').replace(
      queryParameters: {'farmName': farmName, 'lotNumber': lotNumber, 'skip': '$skip', 'limit': '$limit'},
    );
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return LotMortalityCumulHistoryPagedResult.fromMap(jsonDecode(response.body));
    }
    return LotMortalityCumulHistoryPagedResult(data: []);
  }

  Future<LotExitCumul?> getLotExitCumul(String farmName, String lotNumber) async {
    final uri = Uri.parse('$baseUrl/cumuls/exits').replace(
      queryParameters: {'farmName': farmName, 'lotNumber': lotNumber},
    );
    final response = await http.get(uri);
    if (response.statusCode == 200 && response.body != 'null') {
      final data = jsonDecode(response.body);
      if (data == null) return null;
      return LotExitCumul.fromMap(data);
    }
    return null;
  }

  Future<({LotExitCumul? cumul, String? error})> addLotExitCumul({
    required String farmName,
    required String lotNumber,
    required String reasonId,
    required String reasonName,
    int femaleCount = 0,
    int maleCount = 0,
  }) async {
    final response = await http.post(
      Uri.parse('$baseUrl/cumuls/exits/add'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode({
        'farmName': farmName,
        'lotNumber': lotNumber,
        'reasonId': reasonId,
        'reasonName': reasonName,
        'femaleCount': femaleCount,
        'maleCount': maleCount,
        'performedBy': _redacteurName,
      }),
    );
    if (response.statusCode == 200) {
      return (cumul: LotExitCumul.fromMap(jsonDecode(response.body)), error: null);
    }
    try {
      return (cumul: null, error: jsonDecode(response.body)['detail']?.toString() ?? 'Erreur inconnue');
    } catch (_) {
      return (cumul: null, error: 'Erreur inconnue');
    }
  }

  Future<List<BuildingCumulItem>> getBuildingCumuls() async {
    final response = await http.get(Uri.parse('$baseUrl/cumuls/building-tracking'));
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return (data['items'] as List<dynamic>? ?? [])
          .map((i) => BuildingCumulItem.fromMap(i as Map<String, dynamic>))
          .toList();
    }
    return [];
  }

  // ---- Suivi bâtiment (effectifs + aliments, ferme par ferme) ----

  Future<List<BuildingTrackingItem>> getBuildingTracking() async {
    final response = await http.get(Uri.parse('$baseUrl/daily-reports/building-tracking'));
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return (data['items'] as List<dynamic>? ?? [])
          .map((i) => BuildingTrackingItem.fromMap(i as Map<String, dynamic>))
          .toList();
    }
    return [];
  }

  /// Récapitulatif par lot (en cours + passés) d'un bâtiment.
  Future<List<BuildingLotSummary>> getBuildingLots(String farmId) async {
    final response = await http.get(Uri.parse('$baseUrl/daily-reports/building-tracking/$farmId/lots'));
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return (data['lots'] as List<dynamic>? ?? [])
          .map((l) => BuildingLotSummary.fromMap(l as Map<String, dynamic>))
          .toList();
    }
    return [];
  }

  Future<({int totalCount, List<FarmDailyReport> data})> getBuildingTrackingHistory(
    String farmId, {
    String? lotNumber,
    int skip = 0,
    int limit = 20,
  }) async {
    final uri = Uri.parse('$baseUrl/daily-reports/building-tracking/$farmId/history').replace(
      queryParameters: {
        if (lotNumber != null) 'lotNumber': lotNumber,
        'skip': '$skip',
        'limit': '$limit',
      },
    );
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return (
        totalCount: (data['totalCount'] as num?)?.toInt() ?? 0,
        data: (data['data'] as List<dynamic>? ?? [])
            .map((r) => FarmDailyReport.fromMap(r as Map<String, dynamic>))
            .toList(),
      );
    }
    return (totalCount: 0, data: <FarmDailyReport>[]);
  }

  Future<List<WeeklyTrackingPoint>> getBuildingTrackingWeeklyChart(
    String farmId, {
    String? lotNumber,
  }) async {
    final uri = Uri.parse('$baseUrl/daily-reports/building-tracking/$farmId/weekly-chart').replace(
      queryParameters: lotNumber != null ? {'lotNumber': lotNumber} : null,
    );
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      final data = jsonDecode(response.body);
      return (data['points'] as List<dynamic>? ?? [])
          .map((p) => WeeklyTrackingPoint.fromMap(p as Map<String, dynamic>))
          .toList();
    }
    return [];
  }

  Future<TransferHistoryPagedResult> getTransfersHistory(
    String farmId, {
    String? lotNumber,
    int skip = 0,
    int limit = 20,
  }) async {
    final uri = Uri.parse('$baseUrl/daily-reports/building-tracking/$farmId/transfers-history').replace(
      queryParameters: {
        if (lotNumber != null) 'lotNumber': lotNumber,
        'skip': '$skip',
        'limit': '$limit',
      },
    );
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return TransferHistoryPagedResult.fromMap(jsonDecode(response.body));
    }
    return TransferHistoryPagedResult(data: []);
  }

  Future<ExitHistoryPagedResult> getExitsHistory(
    String farmId, {
    String? lotNumber,
    String? reasonId,
    int skip = 0,
    int limit = 20,
  }) async {
    final uri = Uri.parse('$baseUrl/daily-reports/building-tracking/$farmId/exits-history').replace(
      queryParameters: {
        if (lotNumber != null) 'lotNumber': lotNumber,
        if (reasonId != null) 'reasonId': reasonId,
        'skip': '$skip',
        'limit': '$limit',
      },
    );
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return ExitHistoryPagedResult.fromMap(jsonDecode(response.body));
    }
    return ExitHistoryPagedResult(data: []);
  }

  // ---- Référentiels admin : traitements (vaccins/médicaments) ----

  Future<List<TreatmentReference>> getTreatmentReferences({String? type}) async {
    final uri = Uri.parse('$baseUrl/treatment-references').replace(
      queryParameters: type != null ? {'type': type} : null,
    );
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return (jsonDecode(response.body) as List<dynamic>)
          .map((t) => TreatmentReference.fromMap(t as Map<String, dynamic>))
          .toList();
    }
    return [];
  }

  Future<TreatmentReference?> createTreatmentReference(TreatmentReference ref) async {
    final response = await http.post(
      Uri.parse('$baseUrl/treatment-references'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(ref.toMap()),
    );
    if (response.statusCode == 201) {
      return TreatmentReference.fromMap(jsonDecode(response.body));
    }
    return null;
  }

  Future<void> updateTreatmentReference(TreatmentReference ref) async {
    await http.put(
      Uri.parse('$baseUrl/treatment-references/${ref.id}'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(ref.toMap()),
    );
  }

  Future<void> deleteTreatmentReference(String id) async {
    await http.delete(Uri.parse('$baseUrl/treatment-references/$id'));
  }

  // ---- Référentiels admin : motifs de sortie de sujets (ventes, réformes…) ----

  Future<List<ExitReason>> getExitReasons() async {
    final response = await http.get(Uri.parse('$baseUrl/exit-reasons'));
    if (response.statusCode == 200) {
      return (jsonDecode(response.body) as List<dynamic>)
          .map((r) => ExitReason.fromMap(r as Map<String, dynamic>))
          .toList();
    }
    return [];
  }

  /// Crée (id null) ou modifie un motif ; renvoie le message d'erreur du serveur, ou null.
  Future<String?> saveExitReason(ExitReason reason) async {
    final response = reason.id == null
        ? await http.post(
            Uri.parse('$baseUrl/exit-reasons'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(reason.toMap()),
          )
        : await http.put(
            Uri.parse('$baseUrl/exit-reasons/${reason.id}'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode(reason.toMap()),
          );
    if (response.statusCode == 200 || response.statusCode == 201) return null;
    try {
      return jsonDecode(response.body)['detail']?.toString() ?? 'Erreur inconnue';
    } catch (_) {
      return 'Erreur inconnue';
    }
  }

  Future<void> deleteExitReason(String id) async {
    await http.delete(Uri.parse('$baseUrl/exit-reasons/$id'));
  }

  // ---- Référentiels admin : personnel affecté à une ferme ----

  Future<List<FarmStaff>> getFarmStaff(String farmId) async {
    final uri = Uri.parse(
      '$baseUrl/farm-staff',
    ).replace(queryParameters: {'farmId': farmId});
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return (jsonDecode(response.body) as List<dynamic>)
          .map((s) => FarmStaff.fromMap(s as Map<String, dynamic>))
          .toList();
    }
    return [];
  }

  /// Vue admin globale, toutes fermes confondues + non affectés (voir AdminFarmStaffScreen) —
  /// distincte de getFarmStaff(farmId), toujours scopée à une ferme, utilisée côté rédacteur.
  Future<List<FarmStaff>> getAllFarmStaff() async {
    final response = await http.get(Uri.parse('$baseUrl/farm-staff/all'));
    if (response.statusCode == 200) {
      return (jsonDecode(response.body) as List<dynamic>)
          .map((s) => FarmStaff.fromMap(s as Map<String, dynamic>))
          .toList();
    }
    return [];
  }

  Future<FarmStaff?> createFarmStaff(FarmStaff staff) async {
    final response = await http.post(
      Uri.parse('$baseUrl/farm-staff'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(staff.toMap()),
    );
    if (response.statusCode == 201) {
      return FarmStaff.fromMap(jsonDecode(response.body));
    }
    return null;
  }

  Future<void> updateFarmStaff(FarmStaff staff) async {
    await http.put(
      Uri.parse('$baseUrl/farm-staff/${staff.id}'),
      headers: {'Content-Type': 'application/json'},
      body: jsonEncode(staff.toMap()),
    );
  }

  Future<void> deleteFarmStaff(String id) async {
    await http.delete(Uri.parse('$baseUrl/farm-staff/$id'));
  }

  // ---- Notifications ----

  Future<NotificationListResult> getNotifications(
    String userId, {
    int skip = 0,
    int limit = 20,
  }) async {
    final uri = Uri.parse('$baseUrl/notifications').replace(
      queryParameters: {'userId': userId, 'skip': '$skip', 'limit': '$limit'},
    );
    final response = await http.get(uri);
    if (response.statusCode == 200) {
      return NotificationListResult.fromMap(jsonDecode(response.body));
    }
    return NotificationListResult(unreadCount: 0, data: []);
  }

  Future<void> markNotificationRead(String id) async {
    await http.post(Uri.parse('$baseUrl/notifications/$id/read'));
  }

  void logout() {
    currentUser = null;
  }

  Future<void> close() async {
    // Nothing to close for http
  }
}
