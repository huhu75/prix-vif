// v2.8.0 : comparer au kg / L — prix au kg / L à côté de chaque prix, page Catégorie
import 'package:flutter_test/flutter_test.dart';
import 'package:prix_vif/analytics/analytics.dart';
import 'package:prix_vif/models.dart';
import 'package:prix_vif/models/hive_models.dart';
import 'package:prix_vif/models/product_category.dart';
import 'package:prix_vif/utils/unit_price.dart';

final _day = DateTime(2026, 11, 10);

ScannedItem _item(
  String id,
  String barcode,
  double price,
  String store, {
  double? quantity,
  String? unit,
  int day = 0,
  String? name,
  String? nutriscore,
  String? imageUrl,
}) =>
    ScannedItem(
      id: id,
      name: name ?? 'Produit $barcode',
      brand: 'Marque',
      price: price,
      quantity: quantity,
      unit: unit,
      scanDate: _day.add(Duration(days: day)),
      barcode: barcode,
      storeName: store,
      nutriscore: nutriscore,
      imageUrl: imageUrl,
    );

List<ProductObservation> _observations(List<ScannedItem> items) =>
    ProductObservation.fromSessions([ScanSession(id: 's', date: _day, items: items)]);

void main() {
  group('Contenance d\'un produit', () {
    test('celle du dernier scan, jamais celle d\'un lot de ticket ni d\'une ligne comptée', () {
      final size = productPackageSize(_observations([
        _item('1', 'a', 2.00, 'Leclerc', quantity: 500, unit: 'g'),
        _item('2', 'a', 3.00, 'Lidl', quantity: 2, unit: 'x 250 g', day: 2),
        _item('3', 'a', 1.80, 'Aldi', quantity: 3, unit: 'unité', day: 3),
      ]));
      expect(size, const PackageSize(0.5, PriceUnit.kilogram));
    });

    test('inconnue quand aucun relevé n\'a de contenance', () {
      expect(productPackageSize(_observations([_item('1', 'a', 2.00, 'Leclerc')])), isNull);
    });

    test('prix au kg : le sien, sinon avec la contenance du produit (× le nombre d\'articles du ticket)', () {
      const size = PackageSize(1, PriceUnit.liter);
      final o = _observations([
        _item('1', 'a', 1.20, 'Leclerc', quantity: 1.5, unit: 'L'),
        _item('2', 'a', 1.10, 'Lidl'),
        _item('3', 'a', 3.00, 'Aldi', quantity: 2, unit: 'unité'),
      ]);
      expect(unitPriceOf(o[0], size)!.value, closeTo(0.80, 0.001));
      expect(unitPriceOf(o[1], size)?.format(), '1,10 €/L');
      expect(unitPriceOf(o[2], size)!.value, closeTo(1.50, 0.001));
      expect(unitPriceOf(o[2], size)!.unit, PriceUnit.liter);
      // Sans contenance connue : rien de plus que le relevé
      expect(unitPriceOf(o[1], null), isNull);
    });

    test('contenance lisible', () {
      expect(formatPackageSize(const PackageSize(0.5, PriceUnit.kilogram)), '500 g');
      expect(formatPackageSize(const PackageSize(1.5, PriceUnit.liter)), '1,5 L');
      expect(formatPackageSize(const PackageSize(0.75, PriceUnit.liter)), '75 cl');
      expect(formatPackageSize(const PackageSize(6, PriceUnit.piece)), '6 pièces');
    });
  });

  group('Comparatif des magasins au kg / L', () {
    // Lait 1 L scanné chez Leclerc ; relevé sans contenance chez Lidl (ticket)
    final sessions = [
      ScanSession(id: 's', date: _day, items: [
        _item('1', 'lait', 1.20, 'Leclerc', quantity: 1, unit: 'L'),
        _item('2', 'lait', 1.05, 'Lidl', day: 1),
      ]),
    ];

    test('chaque magasin a son prix au litre, même relevé sans contenance', () {
      final prices = ProductStorePrices.forProduct(sessions, 'bc_lait')!;
      expect(prices.size, const PackageSize(1, PriceUnit.liter));
      expect({for (final p in prices.storePrices) p.storeName: p.unitPrice?.format()},
          {'Lidl': '1,05 €/L', 'Leclerc': '1,20 €/L'});
      expect(ProductStorePrices.calculate(sessions).single.cheapest.unitPrice?.format(), '1,05 €/L');
    });

    test('le prix saisi a aussi son prix au litre, avec la contenance saisie si elle manque', () {
      final prices = ProductStorePrices.forProduct(sessions, 'bc_lait')!;
      final rows = buildStorePriceRows(prices, currentStore: 'Leclerc', typedPrice: 0.99);
      expect(rows.first.storeName, 'Leclerc');
      expect(rows.first.unitPrice?.format(), '0,99 €/L');

      final unknown = ProductStorePrices(productId: 'x', name: 'X', storePrices: [StorePrice('Lidl', 2.00, _day)]);
      expect(buildStorePriceRows(unknown).single.unitPrice, isNull);
      final typed = buildStorePriceRows(unknown, size: const PackageSize(0.5, PriceUnit.kilogram));
      expect(typed.single.unitPrice?.format(), '4,00 €/kg');
    });

    test('Ma liste : le prix au litre du magasin le moins cher', () {
      final analysis = ShoppingListAnalysis.calculate(sessions, [
        ShoppingListItem(productKey: 'bc_lait', productId: 'lait', name: 'Lait', quantity: 1, addedAt: _day),
      ]);
      expect(analysis.entries.single.cheapest.key, 'Lidl');
      expect(analysis.entries.single.cheapestUnitPrice?.format(), '1,05 €/L');
    });
  });

  group('Page Catégorie', () {
    const pates = ProductCategory(id: 'en:pastas', label: 'Pâtes');
    // A : 500 g, 1,00 € chez Leclerc et 0,90 € chez Lidl (1,80 €/kg) ; B : 1 kg à 1,50 € (1,50 €/kg),
    // Nutri-Score A ; C : sans contenance
    final sessions = [
      ScanSession(id: 's', date: _day, items: [
        _item('1', 'a', 1.00, 'Leclerc', quantity: 500, unit: 'g', nutriscore: 'c'),
        _item('2', 'a', 0.90, 'Lidl', day: 1),
        _item('3', 'b', 1.50, 'Leclerc', quantity: 1, unit: 'kg', nutriscore: 'A', imageUrl: 'https://img/b.jpg'),
        _item('4', 'c', 0.70, 'Aldi'),
      ]),
    ];
    final categories = {'bc_a': pates, 'bc_b': pates, 'bc_c': pates};

    test('un produit par ligne, le moins cher au kg en tête, sans contenance à la fin', () {
      final group = CategoryGroup.forCategory('en:pastas', sessions, categories)!;
      expect(group.unit, PriceUnit.kilogram);
      expect(group.products.map((p) => p.productKey), ['bc_b', 'bc_a', 'bc_c']);
      expect(group.comparableProducts.map((p) => p.unitPrice!.format()), ['1,50 €/kg', '1,80 €/kg']);
      // A : sa meilleure offre est Lidl, relevée sans contenance (celle de son autre relevé)
      final a = group.products[1];
      expect(a.best.storeName, 'Lidl');
      expect(a.storeCount, 2);
      expect(a.nutriscore, 'c');
      // B : Nutri-Score et photo
      expect(group.products.first.nutriscore, 'a');
      expect(group.products.first.imageUrl, 'https://img/b.jpg');
      // C : contenance inconnue
      expect(group.products.last.comparable, isFalse);
      expect(group.products.last.unitPrice, isNull);
    });
  });
}

