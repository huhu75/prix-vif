import 'package:flutter_test/flutter_test.dart';
import 'package:prix_vif/analytics/analytics.dart';
import 'package:prix_vif/models.dart';
import 'package:prix_vif/models/hive_models.dart';

ScannedItem _item(String id, String name, double price, String store, DateTime date, {String? barcode}) =>
    ScannedItem(
      id: id,
      name: name,
      brand: 'Marque',
      price: price,
      scanDate: date,
      barcode: barcode ?? name.toLowerCase(),
      storeName: store,
    );

List<ScanSession> _sessions() {
  final d1 = DateTime(2026, 11, 1);
  final d2 = DateTime(2026, 11, 10);
  return [
    ScanSession(id: 's1', date: d1, items: [
      _item('1', 'Lait', 1.20, 'Carrefour', d1),
      _item('2', 'Pain', 1.00, 'Carrefour', d1),
      _item('3', 'Lessive', 4.50, 'Carrefour', d1),
      _item('4', 'Jus', 2.00, 'Carrefour', d1), // un seul magasin
    ]),
    ScanSession(id: 's2', date: d2, items: [
      _item('5', 'Lait', 0.99, 'Leclerc', d2),
      _item('6', 'Pain', 1.10, 'Leclerc', d2),
      _item('7', 'Lessive', 3.90, 'Leclerc', d2),
    ]),
  ];
}

ShoppingListItem _listItem(String barcode, String name, {double quantity = 1}) => ShoppingListItem(
      productKey: 'bc_$barcode',
      productId: barcode,
      name: name,
      quantity: quantity,
      addedAt: DateTime(2026, 11, 20),
    );

void main() {
  test('entries avec derniers prix par magasin, quantités prises en compte', () {
    final analysis = ShoppingListAnalysis.calculate(_sessions(), [
      _listItem('lait', 'Lait', quantity: 2),
      _listItem('pain', 'Pain'),
    ]);
    expect(analysis.entries.length, 2);
    final lait = analysis.entries.firstWhere((e) => e.item.productId == 'lait');
    expect(lait.latestPriceByStore, {'Carrefour': 1.20, 'Leclerc': 0.99});
    expect(lait.isCompared, isTrue);
    expect(lait.cheapest.key, 'Leclerc');
    expect(lait.cheapestTotal, 0.99 * 2); // quantité × prix
    final pain = analysis.entries.firstWhere((e) => e.item.productId == 'pain');
    expect(pain.cheapest.key, 'Carrefour');
  });

  test('meilleur magasin unique = plus de couverture puis total le plus bas', () {
    final analysis = ShoppingListAnalysis.calculate(_sessions(), [
      _listItem('lait', 'Lait'),
      _listItem('pain', 'Pain'),
      _listItem('lessive', 'Lessive'),
      _listItem('jus', 'Jus'),
    ]);
    // Leclerc couvre 3 produits (lait, pain, lessive), Carrefour 4 (dont jus)
    expect(analysis.bestSingleStore.storeName, 'Carrefour');
    expect(analysis.bestSingleStore.coveredCount, 4);
    expect(analysis.singleTotal, 1.20 + 1.00 + 4.50 + 2.00);
    // Sans le jus (inconnu chez Leclerc) : Leclerc couvre 3, Carrefour 3, total Leclerc plus bas
    final withoutJus = ShoppingListAnalysis.calculate(_sessions(), [
      _listItem('lait', 'Lait'),
      _listItem('pain', 'Pain'),
      _listItem('lessive', 'Lessive'),
    ]);
    expect(withoutJus.bestSingleStore.storeName, 'Leclerc');
    expect(withoutJus.singleTotal, 0.99 + 1.10 + 3.90);
  });

  test('panier panaché : chaque produit là où il est le moins cher, économie vs magasin unique', () {
    final analysis = ShoppingListAnalysis.calculate(_sessions(), [
      _listItem('lait', 'Lait'),
      _listItem('pain', 'Pain'),
      _listItem('lessive', 'Lessive'),
    ]);
    expect(analysis.optimalPlan.keys.toList()..sort(), ['Carrefour', 'Leclerc']);
    expect(analysis.optimalPlan['Leclerc']!.map((e) => e.item.productId), ['lait', 'lessive']);
    expect(analysis.optimalPlan['Carrefour']!.map((e) => e.item.productId), ['pain']);
    // Panaché : 0.99 + 1.00 + 3.90 = 5.89 ; Leclerc seul : 5.99 → économie 0.10
    expect(analysis.optimalTotal, closeTo(5.89, 0.001));
    expect(analysis.savingVsSingleStore, closeTo(0.10, 0.001));
  });

  test('conclusion à partir de 3 produits comparés (même règle que le panier)', () {
    final two = ShoppingListAnalysis.calculate(_sessions(), [
      _listItem('lait', 'Lait'),
      _listItem('pain', 'Pain'),
    ]);
    expect(two.isConclusive, isFalse);
    final three = ShoppingListAnalysis.calculate(_sessions(), [
      _listItem('lait', 'Lait'),
      _listItem('pain', 'Pain'),
      _listItem('lessive', 'Lessive'),
    ]);
    expect(three.isConclusive, isTrue);
  });

  test('produits sans prix relevé et missing du meilleur magasin', () {
    final analysis = ShoppingListAnalysis.calculate(_sessions(), [
      _listItem('lait', 'Lait'),
      _listItem('pain', 'Pain'),
      _listItem('lessive', 'Lessive'),
      _listItem('jus', 'Jus'),
      _listItem('inconnu', 'Mystère'),
    ]);
    expect(analysis.unknownPrice.map((e) => e.item.productId), ['inconnu']);
    // Meilleur magasin unique = Carrefour (4 produits) ; jus est chez Carrefour donc pas missing
    expect(analysis.bestSingleStore.storeName, 'Carrefour');
    expect(analysis.bestSingleStore.missing.map((e) => e.item.productId), ['inconnu']);
  });

  test('dernier prix retenu par magasin (pas le premier)', () {
    final sessions = [
      ScanSession(id: 's1', date: DateTime(2026, 11, 1), items: [_item('1', 'Lait', 1.50, 'Carrefour', DateTime(2026, 11, 1))]),
      ScanSession(id: 's2', date: DateTime(2026, 11, 15), items: [_item('2', 'Lait', 1.10, 'Carrefour', DateTime(2026, 11, 15))]),
    ];
    final analysis = ShoppingListAnalysis.calculate(sessions, [_listItem('lait', 'Lait')]);
    expect(analysis.entries.single.latestPriceByStore, {'Carrefour': 1.10});
  });
}
