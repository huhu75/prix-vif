import 'package:flutter_test/flutter_test.dart';
import 'package:prix_vif/analytics/analytics.dart';
import 'package:prix_vif/models.dart';
import 'package:prix_vif/models/product_category.dart';

ScannedItem _spread(
  String id,
  String barcode,
  String name,
  double price,
  String store, {
  String? nutriscore,
  double? quantity = 400,
  String? unit = 'g',
}) =>
    ScannedItem(
      id: id,
      name: name,
      brand: 'Marque',
      price: price,
      quantity: quantity,
      unit: unit,
      scanDate: DateTime(2026, 11, 20),
      barcode: barcode,
      storeName: store,
      nutriscore: nutriscore,
    );

void main() {
  const spreads = ProductCategory(id: 'en:spreads', label: 'Pâtes à tartiner');

  group('Nutri-Score helpers', () {
    test('seul D ou E déclenche les équivalents mieux notés', () {
      expect(isPoorNutriscore('e'), isTrue);
      expect(isPoorNutriscore('D'), isTrue);
      expect(isPoorNutriscore('c'), isFalse);
      expect(isPoorNutriscore('b'), isFalse);
      expect(isPoorNutriscore('a'), isFalse);
      expect(isPoorNutriscore(null), isFalse);
      expect(isPoorNutriscore('unknown'), isFalse);
    });

    test('isBetterNutriscore exige au moins une lettre de mieux', () {
      expect(isBetterNutriscore('d', 'e'), isTrue);
      expect(isBetterNutriscore('a', 'd'), isTrue);
      expect(isBetterNutriscore('d', 'd'), isFalse);
      expect(isBetterNutriscore('e', 'd'), isFalse);
      expect(isBetterNutriscore(null, 'e'), isFalse);
    });
  });

  group('HealthierEquivalents.select', () {
    test('retourne vide si le produit a un Nutri-Score A, B, C ou inconnu', () {
      final sessions = [
        ScanSession(id: 's1', date: DateTime(2026, 11, 20), storeName: 'Leclerc', items: [
          _spread('1', '111', 'Produit C', 2.00, 'Leclerc', nutriscore: 'c'),
          _spread('2', '222', 'Produit A', 2.50, 'Leclerc', nutriscore: 'a'),
        ]),
      ];
      final categories = {'bc_111': spreads, 'bc_222': spreads};
      final group = CategoryGroup.forCategory('en:spreads', sessions, categories);

      expect(
        HealthierEquivalents.select(
          productKey: 'bc_111',
          nutriscore: 'c',
          categoryGroup: group,
          offCandidates: const [
            OffEquivalentCandidate(barcode: '999', name: 'OFF A', nutriscore: 'a'),
          ],
        ),
        isEmpty,
      );
      expect(
        HealthierEquivalents.select(productKey: 'bc_111', nutriscore: null, categoryGroup: group),
        isEmpty,
      );
    });

    test('priorise ceux du foyer avec leur prix, puis complète avec Open Food Facts jusqu\'à 3', () {
      final sessions = [
        ScanSession(id: 's1', date: DateTime(2026, 11, 20), storeName: 'Leclerc', items: [
          _spread('1', '111', 'Nutella', 3.20, 'Leclerc', nutriscore: 'e'),
          _spread('2', '222', 'Pâte C chère', 3.00, 'Leclerc', nutriscore: 'c'),
          _spread('3', '333', 'Pâte B', 2.80, 'Carrefour', nutriscore: 'b'),
          _spread('4', '444', 'Pâte E aussi', 1.90, 'Lidl', nutriscore: 'e'),
        ]),
      ];
      final categories = {
        'bc_111': spreads,
        'bc_222': spreads,
        'bc_333': spreads,
        'bc_444': spreads,
      };
      final group = CategoryGroup.forCategory('en:spreads', sessions, categories);

      final result = HealthierEquivalents.select(
        productKey: 'bc_111',
        nutriscore: 'e',
        categoryGroup: group,
        scannedProductKeys: const {'bc_111', 'bc_222', 'bc_333', 'bc_444'},
        offCandidates: const [
          // Déjà scanné par le foyer → doit être exclu d'OFF
          OffEquivalentCandidate(barcode: '333', name: 'Pâte B', nutriscore: 'b'),
          // Même note E → exclu
          OffEquivalentCandidate(barcode: '555', name: 'Autre E', nutriscore: 'e'),
          // Jamais scanné, noté C et A → A passe devant C
          OffEquivalentCandidate(barcode: '666', name: 'Pâte OFF C', nutriscore: 'c'),
          OffEquivalentCandidate(barcode: '777', name: 'Purée de noisettes A', brand: 'Jean Hervé', nutriscore: 'a'),
        ],
      );

      expect(result, hasLength(3));
      // 2 du foyer d'abord : B avant C
      expect(result[0].name, 'Pâte B');
      expect(result[0].isHousehold, isTrue);
      expect(result[0].price, 2.80);
      expect(result[0].storeName, 'Carrefour');

      expect(result[1].name, 'Pâte C chère');
      expect(result[1].isHousehold, isTrue);

      // 3e pris sur Open Food Facts (jamais scanné, meilleur score A)
      expect(result[2].name, 'Purée de noisettes A');
      expect(result[2].isHousehold, isFalse);
      expect(result[2].price, isNull);
      expect(result[2].nutriscore, 'a');
      expect(result[2].barcode, '777');
    });

    test('pour un Nutri-Score D, exclut D et E mais garde A, B et C', () {
      final result = HealthierEquivalents.select(
        productKey: 'bc_111',
        nutriscore: 'd',
        offCandidates: const [
          OffEquivalentCandidate(barcode: '2', name: 'Produit D', nutriscore: 'd'),
          OffEquivalentCandidate(barcode: '3', name: 'Produit E', nutriscore: 'e'),
          OffEquivalentCandidate(barcode: '4', name: 'Produit C', nutriscore: 'c'),
          OffEquivalentCandidate(barcode: '5', name: 'Produit B', nutriscore: 'b'),
        ],
      );

      expect(result.map((e) => e.name), ['Produit B', 'Produit C']);
    });

    test('ne dépasse pas 3 si le foyer a déjà 3 équivalents mieux notés', () {
      final sessions = [
        ScanSession(id: 's1', date: DateTime(2026, 11, 20), storeName: 'Leclerc', items: [
          _spread('0', '100', 'Nutella', 3.50, 'Leclerc', nutriscore: 'e'),
          _spread('1', '101', 'Équivalent A cher', 4.00, 'Leclerc', nutriscore: 'a', quantity: 400, unit: 'g'),
          _spread('2', '102', 'Équivalent A moins cher', 2.00, 'Leclerc', nutriscore: 'a', quantity: 400, unit: 'g'),
          _spread('3', '103', 'Équivalent B', 2.20, 'Leclerc', nutriscore: 'b', quantity: 400, unit: 'g'),
          _spread('4', '104', 'Équivalent C', 1.80, 'Leclerc', nutriscore: 'c', quantity: 400, unit: 'g'),
        ]),
      ];
      final categories = {
        for (final code in ['100', '101', '102', '103', '104']) 'bc_$code': spreads,
      };
      final group = CategoryGroup.forCategory('en:spreads', sessions, categories);

      final result = HealthierEquivalents.select(
        productKey: 'bc_100',
        nutriscore: 'e',
        categoryGroup: group,
        offCandidates: const [
          OffEquivalentCandidate(barcode: '999', name: 'OFF A', nutriscore: 'a'),
        ],
      );

      expect(result, hasLength(3));
      expect(result.every((e) => e.isHousehold), isTrue);
      expect(result.map((e) => e.name), [
        'Équivalent A moins cher',
        'Équivalent A cher',
        'Équivalent B',
      ]);
    });
  });
}
