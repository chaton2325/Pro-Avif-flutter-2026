import 'package:flutter_test/flutter_test.dart';
import 'package:pro_avif/models/access.dart';

/// Lecture des permissions renvoyées par le serveur (GET /access/effective) pour les
/// mouvements de stock : ce qui fait apparaître ou non les boutons.
EffectiveAccess _access(List<Map<String, dynamic>> perms, {List<String> farmIds = const []}) =>
    EffectiveAccess.fromMap({'permissions': perms, 'modules': ['stock'], 'farmIds': farmIds});

Map<String, dynamic> _all(String key) => {'key': key, 'all': true, 'farmIds': <String>[], 'usineIds': <String>[]};

void main() {
  test('créer un transfert sans pouvoir valider son expédition', () {
    final a = _access([_all('stock.livrer'), _all('stock.recevoir')], farmIds: ['f1']);
    expect(a.can('stock.livrer'), isTrue);
    expect(a.can('stock.recevoir'), isTrue);
    expect(a.can('stock.expedier'), isFalse);
    expect(a.can('stock.deplacer'), isFalse);
    expect(a.farmIds, ['f1']);
  });

  test('une clé du stock (globale) vaut sur tous les bâtiments', () {
    final a = _access([_all('stock.expedier')]);
    expect(a.can('stock.expedier', farmId: 'f1'), isTrue);
    expect(a.can('stock.expedier', farmId: 'f2'), isTrue);
  });

  test('une clé limitée à des fermes ne vaut que sur elles', () {
    final a = _access([
      {
        'key': 'stock.recevoir',
        'all': false,
        'farmIds': ['f1'],
        'usineIds': <String>[],
      },
    ]);
    expect(a.can('stock.recevoir', farmId: 'f1'), isTrue);
    expect(a.can('stock.recevoir', farmId: 'f2'), isFalse);
    expect(a.can('stock.recevoir'), isTrue);
  });

  test('aucune permission : aucun bouton de mouvement', () {
    final a = _access([]);
    for (final k in ['stock.deplacer', 'stock.livrer', 'stock.expedier', 'stock.recevoir', 'stock.sortir']) {
      expect(a.can(k), isFalse, reason: k);
    }
  });
}
