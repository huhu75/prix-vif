import 'package:flutter_test/flutter_test.dart';
import 'package:prix_vif/analytics/analytics.dart';
import 'package:prix_vif/models.dart';

/// Date du jour des tests (voir test/flutter_test_config.dart) : la période
/// commence le 1er septembre
final _today = DateTime(2026, 12, 1);

int _id = 0;

ScannedItem _item(String name, double price, String store, DateTime date, {double? quantity, String? unit}) =>
    ScannedItem(
      id: '${_id++}',
      name: name,
      brand: 'Marque',
      price: price,
      quantity: quantity,
      unit: unit,
      scanDate: date,
      barcode: 'ean_$name',
      storeName: store,
    );

List<ScanSession> _sessions(List<ScannedItem> items) =>
    [ScanSession(id: 's', date: _today, type: 'ticket', items: items)];

/// Un produit relevé le 5 septembre puis le 25 novembre
List<ScannedItem> _pair(String name, double before, double after, String store) => [
      _item(name, before, store, DateTime(2026, 9, 5)),
      _item(name, after, store, DateTime(2026, 11, 25)),
    ];

/// Deux produits stables à 1 €, pour atteindre les 3 produits exigés
List<ScannedItem> _fillers(String store) => [..._pair('Sel', 1, 1, store), ..._pair('Riz', 1, 1, store)];

InflationProduct? _product(BasketInflation inflation, String name) =>
    inflation.stores.expand((s) => s.products).where((p) => p.name == name).firstOrNull;

void main() {
  group('BasketInflation', () {
    test('par magasin : total des mêmes produits avant et maintenant, plus forte hausse d\'abord', () {
      final inflation = BasketInflation.calculate(_sessions([
        ..._pair('Lait', 1.00, 0.95, 'Leclerc'),
        ..._pair('Pain', 2.00, 2.00, 'Leclerc'),
        ..._pair('Café', 4.00, 4.12, 'Leclerc'),
        ..._pair('Lait', 1.00, 1.10, 'Carrefour'),
        ..._pair('Pain', 2.00, 2.30, 'Carrefour'),
        ..._pair('Café', 4.00, 3.95, 'Carrefour'),
      ]));
      expect(inflation.stores.map((s) => s.storeName), ['Carrefour', 'Leclerc']);

      final carrefour = inflation.stores.first;
      expect(carrefour.totalBefore, closeTo(7.00, 0.001));
      expect(carrefour.totalAfter, closeTo(7.35, 0.001));
      expect(carrefour.amount, closeTo(0.35, 0.001));
      expect(carrefour.percent, closeTo(5, 0.001));
      expect(carrefour.isIncrease, isTrue);
      expect(carrefour.months, 3);
      // Ce qui pèse le plus dans la hausse en premier, la baisse à la fin
      expect(carrefour.products.map((p) => p.name), ['Pain', 'Lait', 'Café']);
    });

    test('une baisse du panier n\'est pas une hausse, un écart infime est « stable »', () {
      final inflation = BasketInflation.calculate(_sessions([
        ..._pair('Lait', 2.00, 1.50, 'A'),
        ..._fillers('A'),
        ..._pair('Lait', 4.00, 4.02, 'B'),
        ..._fillers('B'),
      ]));
      final b = inflation.stores.first;
      expect((b.storeName, b.isStable, b.isIncrease), ('B', true, false));
      final a = inflation.stores.last;
      expect((a.storeName, a.isStable, a.isIncrease), ('A', false, false));
      expect(a.percent, closeTo(-12.5, 0.001));
    });

    test('moins de 3 produits comparés dans un magasin : pas de conclusion', () {
      final inflation = BasketInflation.calculate(_sessions([
        ..._pair('Lait', 1.00, 1.50, 'Lidl'),
        ..._pair('Pain', 1.00, 1.50, 'Lidl'),
        // Relevé une seule fois : rien à comparer
        _item('Café', 4.00, 'Lidl', DateTime(2026, 11, 25)),
        _item('Café', 4.00, 'Monoprix', DateTime(2026, 11, 25)),
      ]));
      expect(inflation.isConclusive, isFalse);
      expect(inflation.pendingStores, ['Lidl']);
    });

    test('un produit relevé dans deux magasins différents ne se compare pas', () {
      final inflation = BasketInflation.calculate(_sessions([
        for (final name in ['Lait', 'Pain', 'Café']) ...[
          _item(name, 1.00, 'A', DateTime(2026, 9, 5)),
          _item(name, 2.00, 'B', DateTime(2026, 11, 25)),
        ],
      ]));
      expect(inflation.isConclusive, isFalse);
      expect(inflation.pendingStores, isEmpty);
    });

    test('le prix d\'avant est le plus proche du début de la période', () {
      final inflation = BasketInflation.calculate(_sessions([
        _item('Lait', 0.50, 'A', DateTime(2026, 3, 1)), // bien trop vieux
        _item('Lait', 0.90, 'A', DateTime(2026, 8, 19)),
        _item('Lait', 1.00, 'A', DateTime(2026, 8, 30)), // 2 jours avant : retenu
        _item('Lait', 1.40, 'A', DateTime(2026, 9, 20)),
        _item('Lait', 1.20, 'A', DateTime(2026, 11, 25)),
        ..._fillers('A'),
      ]));
      final lait = _product(inflation, 'Lait')!;
      expect((lait.before, lait.after), (1.00, 1.20));
      expect(lait.beforeDate, DateTime(2026, 8, 30));
    });

    test('sans relevé au début de la période, le premier depuis compte', () {
      final inflation = BasketInflation.calculate(_sessions([
        _item('Lait', 0.50, 'A', DateTime(2026, 8, 17)), // 15 jours avant : trop vieux
        _item('Lait', 1.10, 'A', DateTime(2026, 10, 1)),
        _item('Lait', 1.20, 'A', DateTime(2026, 11, 25)),
        ..._fillers('A'),
      ]));
      expect(_product(inflation, 'Lait')!.before, 1.10);
    });

    test('deux relevés à moins de 4 semaines d\'écart ne comptent pas', () {
      List<ScannedItem> lait(DateTime first) => [
            _item('Lait', 1.00, 'A', first),
            _item('Lait', 1.20, 'A', DateTime(2026, 11, 29)),
            ..._pair('Pâtes', 1, 1, 'A'),
            ..._fillers('A'),
          ];
      expect(_product(BasketInflation.calculate(_sessions(lait(DateTime(2026, 11, 2)))), 'Lait'), isNull);
      // Le même jour de la semaine, 4 semaines plus tôt : compte
      expect(_product(BasketInflation.calculate(_sessions(lait(DateTime(2026, 11, 1)))), 'Lait'), isNotNull);
    });

    test('un dernier prix de plus de 60 jours ne dit rien d\'aujourd\'hui', () {
      final inflation = BasketInflation.calculate(_sessions([
        _item('Lait', 1.00, 'A', DateTime(2026, 8, 25)),
        _item('Lait', 1.50, 'A', DateTime(2026, 9, 30)),
        ..._pair('Pâtes', 1, 1, 'A'),
        ..._fillers('A'),
      ]));
      expect(inflation.stores.single.products, hasLength(3));
      expect(_product(inflation, 'Lait'), isNull);
    });

    test('la période annoncée est celle des relevés', () {
      final inflation = BasketInflation.calculate(_sessions([
        for (final name in ['Lait', 'Pain', 'Café']) ...[
          _item(name, 1.00, 'A', DateTime(2026, 10, 26)),
          _item(name, 1.10, 'A', DateTime(2026, 11, 28)),
        ],
      ]));
      expect(inflation.stores.single.months, 1);
    });

    test('une ligne de ticket « 2 × Lait » est ramenée au prix d\'un article', () {
      final inflation = BasketInflation.calculate(_sessions([
        _item('Lait', 1.00, 'A', DateTime(2026, 9, 5), quantity: 1, unit: 'L'),
        _item('Lait', 2.10, 'A', DateTime(2026, 11, 25), quantity: 2, unit: 'x 1 L'),
        _item('Savon', 2.00, 'A', DateTime(2026, 9, 5)),
        _item('Savon', 6.00, 'A', DateTime(2026, 11, 25), quantity: 3, unit: 'unité'),
        // Une contenance n'est pas un nombre d'articles
        _item('Œufs', 3.00, 'A', DateTime(2026, 9, 5), quantity: 6, unit: 'pièces'),
        _item('Œufs', 3.30, 'A', DateTime(2026, 11, 25), quantity: 6, unit: 'pièces'),
      ]));
      expect(_product(inflation, 'Lait')!.after, closeTo(1.05, 0.001));
      expect(_product(inflation, 'Savon')!.after, closeTo(2.00, 0.001));
      expect(_product(inflation, 'Œufs')!.after, closeTo(3.30, 0.001));
    });

    test('un prix à zéro est ignoré', () {
      final inflation = BasketInflation.calculate(_sessions([
        ..._pair('Lait', 0, 1.20, 'A'),
        ..._pair('Pâtes', 1, 1, 'A'),
        ..._fillers('A'),
      ]));
      expect(_product(inflation, 'Lait'), isNull);
    });

    test('sans relevé : rien, et DashboardStats le transmet', () {
      expect(BasketInflation.calculate(const []).isConclusive, isFalse);
      final stats = DashboardStats.fromSessions(_sessions([
        ..._pair('Lait', 1.00, 1.30, 'A'),
        ..._fillers('A'),
      ]));
      expect(stats.inflation.stores.single.percent, closeTo(10, 0.001));
    });
  });
}
