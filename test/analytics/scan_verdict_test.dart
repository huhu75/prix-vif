import 'package:flutter_test/flutter_test.dart';
import 'package:prix_vif/analytics/analytics.dart';
import 'package:prix_vif/utils/dates.dart';

// Aujourd'hui = 1/12/2026 (test/flutter_test_config.dart)
ProductStorePrices _prices(List<StorePrice> storePrices) =>
    ProductStorePrices(productId: '123', name: 'Lait', storePrices: storePrices..sort((a, b) => a.price.compareTo(b.price)));

final _milk = _prices([
  StorePrice('Lidl', 0.95, DateTime(2026, 11, 20)),
  StorePrice('Carrefour', 1.09, DateTime(2026, 11, 21)),
  StorePrice('Monoprix', 1.35, DateTime(2026, 11, 22)),
]);

void main() {
  group('ScanVerdict.calculate', () {
    test('produit jamais relevé : pas de verdict', () {
      expect(ScanVerdict.calculate(null, currentStore: 'Lidl'), isNull);
    });

    test('le plus cher ici : combien de moins ailleurs, en rouge', () {
      final v = ScanVerdict.calculate(_milk, currentStore: 'Monoprix')!;
      expect(v.tone, VerdictTone.bad);
      expect(v.headline, '0,40 € moins cher chez Lidl');
      expect(v.detail, 'Ici, c\'est le plus cher de tes 3 magasins.');
      expect(v.evolution, isNull, reason: 'rien de saisi');
    });

    test('entre les deux : orange, avec les deux prix', () {
      final v = ScanVerdict.calculate(_milk, currentStore: 'Carrefour')!;
      expect(v.tone, VerdictTone.warning);
      expect(v.headline, '0,14 € moins cher chez Lidl');
      expect(v.detail, '0,95 € là-bas, 1,09 € ici.');
    });

    test('le prix saisi décide, et son évolution ici est donnée', () {
      final v = ScanVerdict.calculate(_milk, currentStore: 'Carrefour', typedPrice: 0.90)!;
      expect(v.tone, VerdictTone.good);
      expect(v.headline, 'Bon prix ici');
      expect(v.detail, 'Le moins cher de tes 3 magasins.');
      expect(v.evolution, '−0,19 € (−17 %) depuis le 21/11 ici');
      expect(v.evolutionTone, VerdictTone.good);

      final up = ScanVerdict.calculate(_milk, currentStore: 'Lidl', typedPrice: 0.99)!;
      expect(up.evolution, '+0,04 € (+4 %) depuis le 20/11 ici');
      expect(up.evolutionTone, VerdictTone.bad);

      final same = ScanVerdict.calculate(_milk, currentStore: 'Lidl', typedPrice: 0.95)!;
      expect(same.evolution, 'Même prix que le 20/11 ici');
    });

    test('même prix partout', () {
      final v = ScanVerdict.calculate(
        _prices([StorePrice('Lidl', 1, DateTime(2026, 11, 20)), StorePrice('Aldi', 1, DateTime(2026, 11, 21))]),
        currentStore: 'Aldi',
      )!;
      expect((v.tone, v.headline, v.detail), (VerdictTone.good, 'Bon prix ici', 'Même prix dans tes 2 magasins.'));
    });

    test('pas de prix ici ou pas de magasin : où c\'est le moins cher', () {
      final noPrice = ScanVerdict.calculate(_milk, currentStore: 'Auchan')!;
      expect((noPrice.tone, noPrice.headline, noPrice.detail),
          (VerdictTone.neutral, 'Le moins cher : Lidl à 0,95 €', 'Saisis le prix ici pour comparer.'));

      final noStore = ScanVerdict.calculate(_milk)!;
      expect(noStore.detail, 'Choisis ton magasin pour comparer.');
    });

    test('seul prix récent : « Pas encore comparé », sauf si un vieux prix était moins cher', () {
      final alone = ScanVerdict.calculate(_prices([StorePrice('Lidl', 1, DateTime(2026, 11, 20))]), currentStore: 'Lidl')!;
      expect((alone.tone, alone.headline), (VerdictTone.neutral, 'Pas encore comparé'));

      final withOld = ScanVerdict.calculate(
        _prices([StorePrice('Leclerc', 0.89, DateTime(2026, 8, 1)), StorePrice('Lidl', 1, DateTime(2026, 11, 20))]),
        currentStore: 'Lidl',
      )!;
      expect(withOld.tone, VerdictTone.warning);
      expect(withOld.headline, 'Moins cher chez Leclerc il y a 4 mois');
      expect(withOld.detail, '0,89 € : prix ancien, à vérifier.');
    });

    test('que des prix anciens : le moins cher connu, à vérifier', () {
      final v = ScanVerdict.calculate(
        _prices([StorePrice('Leclerc', 0.89, DateTime(2026, 8, 1)), StorePrice('Lidl', 1, DateTime(2026, 9, 1))]),
        currentStore: 'Lidl',
      )!;
      expect(v.tone, VerdictTone.neutral);
      expect(v.headline, 'Le moins cher connu : Leclerc à 0,89 €');
      expect(v.detail, 'Prix ancien (il y a 4 mois), à vérifier. Saisis le prix ici pour comparer.');
    });

    test('un vieux prix ici ne fait plus dire « à éviter »', () {
      final v = ScanVerdict.calculate(
        _prices([StorePrice('Lidl', 0.95, DateTime(2026, 11, 20)), StorePrice('Carrefour', 1.50, DateTime(2026, 7, 1))]),
        currentStore: 'Carrefour',
      )!;
      expect(v.tone, VerdictTone.neutral);
      expect(v.headline, 'Le moins cher : Lidl à 0,95 €');
    });
  });

  group('ScanVerdict.unusualPrice (garde-fou)', () {
    test('plus de 30 % d\'écart avec le dernier prix d\'ici', () {
      expect(ScanVerdict.unusualPrice(_milk, store: 'Carrefour', typed: 10.90)?.storeName, 'Carrefour');
      expect(ScanVerdict.unusualPrice(_milk, store: 'Carrefour', typed: 0.70)?.price, 1.09);
      expect(ScanVerdict.unusualPrice(_milk, store: 'Carrefour', typed: 1.25), isNull, reason: '+15 %');
    });

    test('jamais relevé ici : le relevé le plus récent ailleurs', () {
      expect(ScanVerdict.unusualPrice(_milk, store: 'Auchan', typed: 12.50)?.storeName, 'Monoprix');
      expect(ScanVerdict.unusualPrice(null, store: 'Auchan', typed: 12.50), isNull);
    });
  });

  test('formatAge : l\'âge d\'un prix comme on le dit', () {
    final now = DateTime(2026, 12, 1, 9);
    expect(formatAge(DateTime(2026, 12, 1, 8), now), 'aujourd\'hui');
    expect(formatAge(DateTime(2026, 11, 30, 23), now), 'hier');
    expect(formatAge(DateTime(2026, 11, 26), now), 'il y a 5 j');
    expect(formatAge(DateTime(2026, 11, 10), now), 'il y a 3 sem.');
    expect(formatAge(DateTime(2026, 8, 1), now), 'il y a 4 mois');
    expect(formatAge(DateTime(2025, 6, 1), now), 'il y a plus d\'un an');
    expect(formatAge(DateTime(2026, 12, 5), now), 'aujourd\'hui', reason: 'jamais dans le futur');
  });
}
