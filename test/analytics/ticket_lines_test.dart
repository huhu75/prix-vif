// Une ligne de ticket « 2 × Lait » est enregistrée avec le prix des deux :
// partout où des prix se comparent, c'est le prix d'un article qui compte
// (v2.13.1).
import 'package:flutter_test/flutter_test.dart';
import 'package:prix_vif/analytics/analytics.dart';
import 'package:prix_vif/models.dart';
import 'package:prix_vif/models/hive_models.dart';
import 'package:prix_vif/models/product_category.dart';

int _id = 0;

ScannedItem _item(String name, double price, String store, int day, {double? quantity = 1, String? unit = 'L'}) =>
    ScannedItem(
      id: '${_id++}',
      name: name,
      brand: 'Marque',
      price: price,
      quantity: quantity,
      unit: unit,
      scanDate: DateTime(2026, 11, day),
      barcode: name.toLowerCase(),
      storeName: store,
      nutriscore: 'b',
    );

ScanSession _barcode(ScannedItem item) => ScanSession(id: 'b${item.id}', date: item.scanDate, items: [item]);

ScanSession _ticket(List<ScannedItem> items) =>
    ScanSession(id: 't${items.first.id}', date: items.first.scanDate, type: 'ticket', items: items);

/// Lait : 1,05 € chez Leclerc, puis « 2 × Lait, 2,10 € » sur un ticket de
/// Leclerc, et 1,20 € chez Lidl
List<ScanSession> _milk() => [
      _barcode(_item('Lait', 1.05, 'Leclerc', 1)),
      _barcode(_item('Lait', 1.20, 'Lidl', 20)),
      _ticket([_item('Lait', 2.10, 'Leclerc', 20, quantity: 2, unit: 'x 1 L')]),
    ];

void main() {
  test('un relevé : le prix d\'un article et le prix payé', () {
    ProductObservation observe(ScanSession session) => ProductObservation.fromSessions([session]).single;

    final milk = observe(_ticket([_item('Lait', 2.10, 'A', 1, quantity: 2, unit: 'x 1 L')]));
    expect((milk.articleCount, milk.paidPrice), (2, 2.10));
    expect(milk.price, closeTo(1.05, 0.001));
    expect(milk.unitPrice!.format(), '1,05 €/L');

    // Sans contenance : « 3 unité »
    final soap = observe(_ticket([_item('Savon', 6.00, 'A', 1, quantity: 3, unit: 'unité')]));
    expect(soap.price, closeTo(2.00, 0.001));
  });

  test('un pack vendu tel quel ou un code-barres scanné est un seul article', () {
    double priceOf(ScanSession session) => ProductObservation.fromSessions([session]).single.price;

    // Pack d'eau avec son propre code-barres (contenance Open Food Facts brute)
    expect(priceOf(_ticket([_item('Eau', 3.54, 'A', 1, quantity: null, unit: '6 x 1,5 L')])), 3.54);
    expect(priceOf(_ticket([_item('Œufs', 3.00, 'A', 1, quantity: 6, unit: 'pièces')])), 3.00);
    expect(priceOf(_ticket([_item('Pâtes', 1.45, 'A', 1, quantity: 500, unit: 'g')])), 1.45);
    // Scanné en rayon : le prix saisi est celui de l'article, quoi que dise sa contenance
    expect(priceOf(_barcode(_item('Eau', 3.54, 'A', 1, quantity: 6, unit: 'x 1.5 L'))), 3.54);
    expect(priceOf(_barcode(_item('Savon', 2.00, 'A', 1, quantity: 3, unit: 'unité'))), 2.00);
  });

  test('hausses : deux laits au même prix ne sont pas une hausse', () {
    expect(PriceChange.calculate(_milk()), isEmpty);

    // Une vraie hausse reste vue, au prix d'un article
    final change = PriceChange.calculate([
      ..._milk(),
      _ticket([_item('Lait', 3.60, 'Leclerc', 25, quantity: 3, unit: 'x 1 L')]),
    ]).single;
    expect(change.previousPrice, closeTo(1.05, 0.001));
    expect(change.latestPrice, closeTo(1.20, 0.001));
  });

  test('au poids : deux achats de bananes au même prix du kilo ne sont pas une hausse', () {
    expect(
      PriceChange.calculate([
        _ticket([_item('Bananes', 1.00, 'Lidl', 1, quantity: 0.5, unit: 'unité')]),
        _ticket([_item('Bananes', 2.40, 'Lidl', 8, quantity: 1.2, unit: 'unité')]),
      ]),
      isEmpty,
    );
  });

  test('exemples du premier lancement : la bouteille d\'eau du ticket à 0,89 €', () {
    final water = ProductObservation.fromSessions(ScanSession.demoSessions).firstWhere((o) => o.articleCount == 6);
    expect(water.price, closeTo(0.89, 0.001));
  });

  test('comparatif et verdict : Leclerc reste le moins cher', () {
    final prices = ProductStorePrices.calculate(_milk()).single;
    expect(prices.cheapest.storeName, 'Leclerc');
    expect(prices.cheapest.price, closeTo(1.05, 0.001));
    expect(prices.priceDiff, closeTo(0.15, 0.001));
    // Le prix au litre tenait déjà compte du nombre d'articles : pas divisé deux fois
    expect(prices.cheapest.unitPrice!.format(), '1,05 €/L');

    final verdict = ScanVerdict.calculate(prices, currentStore: 'Leclerc', typedPrice: 1.05)!;
    expect(verdict.headline, 'Bon prix ici');
    expect(verdict.evolution, 'Même prix que le 20/11 ici');
    expect(ScanVerdict.calculate(prices, currentStore: 'Lidl')!.headline, '0,15 € moins cher chez Leclerc');
  });

  test('garde-fou : le prix habituel d\'un lait n\'est pas inhabituel après un ticket de deux', () {
    final prices = ProductStorePrices.calculate(_milk()).single;
    expect(ScanVerdict.unusualPrice(prices, store: 'Leclerc', typed: 1.05), isNull);
    expect(ScanVerdict.unusualPrice(prices, store: 'Leclerc', typed: 2.10), isNotNull);
  });

  test('panier habituel et inflation', () {
    final basket = ShoppingBasketAnalysis.calculate(_milk())!;
    expect(basket.bestStore.storeName, 'Leclerc');
    expect(basket.products.single.latestPriceByStore['Leclerc'], closeTo(1.05, 0.001));
  });

  test('Ma liste : 3 laits à prendre coûtent 3 fois le prix d\'un lait', () {
    final analysis = ShoppingListAnalysis.calculate(_milk(), [
      ShoppingListItem(
        productKey: 'bc_lait',
        productId: 'lait',
        name: 'Lait',
        quantity: 3,
        addedAt: DateTime(2026, 11, 21),
      ),
    ]);
    final entry = analysis.entries.single;
    expect(entry.cheapest.key, 'Leclerc');
    expect(entry.cheapestTotal, closeTo(3.15, 0.001));
    expect(HereAdvice.of(entry, 'Leclerc').status, HereStatus.best);
  });

  test('« Taper ou chercher » et page Catégorie : le prix d\'un article', () {
    final known = knownProductFor(_milk(), 'bc_lait')!;
    expect(known.cheapest!.storeName, 'Leclerc');
    expect(known.cheapest!.price, closeTo(1.05, 0.001));

    const laits = ProductCategory(id: 'en:milks', label: 'Laits');
    final offer = CategoryGroup.calculate(_milk(), {'bc_lait': laits}).single.cheapest!;
    expect(offer.price, closeTo(1.05, 0.001));
    expect(offer.unitPrice!.format(), '1,05 €/L');
  });

  test('conseil d\'achat : prix et prix au litre d\'un article', () {
    PriceAdvice advise(String store, List<ScanSession> sessions) =>
        PriceAdvice.calculate(sessions: sessions, categories: const {}, productKey: 'bc_lait', store: store);

    final leclerc = advise('Leclerc', _milk());
    expect(leclerc.verdict, AdviceVerdict.recommended);
    expect(leclerc.price, closeTo(1.05, 0.001));
    // Contenance lue sur la ligne de ticket (« 2 x 1 L ») : 1 L par article
    expect(leclerc.unitPrice!.format(), '1,05 €/L');
    expect(advise('Lidl', _milk()).cheaperElsewhere!.storeName, 'Leclerc');
  });
}
