// Ma liste en magasin (v2.10.0) : « Je suis chez X » et « Par magasin »
import 'package:flutter_test/flutter_test.dart';
import 'package:prix_vif/analytics/analytics.dart';
import 'package:prix_vif/models/hive_models.dart';

ShoppingListEntry _entry(String name, Map<String, double> prices, {bool checked = false}) => ShoppingListEntry(
      item: ShoppingListItem(
        productKey: 'bc_${name.toLowerCase()}',
        productId: name.toLowerCase(),
        name: name,
        addedAt: DateTime(2026, 11, 20),
        checked: checked,
      ),
      latestPriceByStore: prices,
    );

List<String> _names(ShoppingListSection section) => [for (final e in section.entries) e.item.name];

void main() {
  // Lait : moins cher chez Leclerc ; Pain : moins cher chez Carrefour ;
  // Jus : seulement chez Carrefour ; Riz : seulement chez Lidl ; Sel : aucun prix
  final lait = _entry('Lait', {'Carrefour': 1.20, 'Leclerc': 0.99});
  final pain = _entry('Pain', {'Carrefour': 1.00, 'Leclerc': 1.10});
  final jus = _entry('Jus', {'Carrefour': 2.00});
  final riz = _entry('Riz', {'Lidl': 1.50});
  final sel = _entry('Sel', {});
  final cafe = _entry('Café', {'Leclerc': 3.00, 'Carrefour': 3.005}); // même prix à un centime près
  final eau = _entry('Eau', {'Leclerc': 0.50}, checked: true);

  group('HereAdvice', () {
    test('le moins cher ici, moins cher ailleurs, jamais relevé ici, sans prix', () {
      final painHere = HereAdvice.of(pain, 'Carrefour');
      expect((painHere.status, painHere.priceHere, painHere.compared), (HereStatus.best, 1.00, true));

      final laitHere = HereAdvice.of(lait, 'Carrefour');
      expect(laitHere.status, HereStatus.cheaperElsewhere);
      expect(laitHere.elsewhere!.key, 'Leclerc');
      expect(laitHere.saving, closeTo(0.21, 1e-9));

      final rizHere = HereAdvice.of(riz, 'Carrefour');
      expect((rizHere.status, rizHere.elsewhere!.key), (HereStatus.notSeenHere, 'Lidl'));

      expect(HereAdvice.of(sel, 'Carrefour').status, HereStatus.noPrice);
    });

    test('relevé seulement ici : le moins cher, sans comparaison', () {
      final jusHere = HereAdvice.of(jus, 'Carrefour');
      expect((jusHere.status, jusHere.compared), (HereStatus.best, false));
    });

    test('même prix à un centime près : le moins cher ici', () {
      expect(HereAdvice.of(cafe, 'Carrefour').status, HereStatus.best);
    });

    test('le magasin est reconnu sans tenir compte des majuscules', () {
      expect(HereAdvice.of(pain, ' carrefour ').status, HereStatus.best);
      expect(storeKeyIn(['Carrefour', 'Leclerc'], 'LECLERC'), 'Leclerc');
    });
  });

  group('listSections', () {
    final entries = [lait, sel, riz, eau, pain, jus];

    test('sans magasin : ordre de la liste, cochés à la fin', () {
      final sections = listSections(entries);
      expect(sections.map((s) => s.kind), [ListSectionKind.toTake, ListSectionKind.checked]);
      expect(_names(sections[0]), ['Lait', 'Sel', 'Riz', 'Pain', 'Jus']);
      expect(_names(sections[1]), ['Eau']);
    });

    test('« Je suis chez Carrefour » : le moins cher ici, puis moins cher ailleurs, jamais relevé ici, sans prix', () {
      final sections = listSections(entries, here: 'Carrefour');
      expect(_names(sections[0]), ['Pain', 'Jus', 'Lait', 'Riz', 'Sel']);
      expect(_names(sections[1]), ['Eau']);
    });

    test('rien de coché : un seul groupe', () {
      expect(listSections([lait, pain]).map((s) => s.kind), [ListSectionKind.toTake]);
    });
  });

  group('storeSections', () {
    final entries = [lait, sel, riz, eau, pain, jus, cafe];

    test('par magasin le moins cher, le plus de produits d\'abord, sans prix puis cochés à la fin', () {
      final sections = storeSections(entries);
      expect(
        [for (final s in sections) (s.kind, s.store, _names(s).join(', '))],
        [
          // Carrefour et Leclerc à égalité (2 produits) : par ordre alphabétique
          (ListSectionKind.store, 'Carrefour', 'Pain, Jus'),
          (ListSectionKind.store, 'Leclerc', 'Lait, Café'),
          (ListSectionKind.store, 'Lidl', 'Riz'),
          (ListSectionKind.noPrice, null, 'Sel'),
          (ListSectionKind.checked, null, 'Eau'),
        ],
      );
    });

    test('« Je suis chez carrefour » : ce qui est le moins cher ici en premier', () {
      final sections = storeSections(entries, here: 'carrefour');
      expect(
        [for (final s in sections) (s.kind, s.store, _names(s).join(', '))],
        [
          (ListSectionKind.here, 'Carrefour', 'Pain, Jus, Café'),
          (ListSectionKind.store, 'Leclerc', 'Lait'),
          (ListSectionKind.store, 'Lidl', 'Riz'),
          (ListSectionKind.noPrice, null, 'Sel'),
          (ListSectionKind.checked, null, 'Eau'),
        ],
      );
    });

    test('magasin où rien n\'est le moins cher : pas de groupe vide', () {
      final sections = storeSections([lait, riz], here: 'Auchan');
      expect(sections.map((s) => s.kind), [ListSectionKind.store, ListSectionKind.store]);
    });
  });
}
