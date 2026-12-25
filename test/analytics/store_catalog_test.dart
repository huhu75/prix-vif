// v2.14.0 : tout ce qui a été relevé dans un magasin, face aux autres magasins
import 'package:flutter_test/flutter_test.dart';
import 'package:prix_vif/analytics/analytics.dart';
import 'package:prix_vif/models.dart';

ScannedItem _item(String product, double price, String? store, DateTime date, {double? quantity, String? unit}) =>
    ScannedItem(
      id: '$product-$store-$date',
      name: product,
      brand: 'Marque',
      price: price,
      quantity: quantity,
      unit: unit,
      scanDate: date,
      barcode: product.toLowerCase(),
      storeName: store,
    );

List<String> _names(StoreCatalog catalog, StoreProductStatus status) =>
    [for (final p in catalog.withStatus(status)) p.name];

void main() {
  final now = DateTime(2026, 12, 1);
  final recent = DateTime(2026, 11, 28);
  final old = DateTime(2026, 8, 1);

  final sessions = [
    ScanSession(id: 's', date: recent, items: [
      // Moins chers chez Leclerc : Lait (0,21 €), Café (1 €)
      _item('Lait', 1.20, 'Carrefour', recent),
      _item('Lait', 0.99, 'Leclerc', recent),
      _item('Café', 5.00, 'Carrefour', recent),
      _item('Café', 4.00, 'Leclerc', recent),
      // Moins cher chez Carrefour
      _item('Pain', 1.00, 'Carrefour', recent),
      _item('Pain', 1.10, 'Leclerc', recent),
      // Seulement chez Carrefour
      _item('Jus', 2.00, 'Carrefour', recent),
      // Prix ancien chez Carrefour, récent chez Leclerc
      _item('Riz', 0.50, 'Carrefour', old),
      _item('Riz', 1.50, 'Leclerc', recent),
      // Sans magasin : dans aucun catalogue
      _item('Sel', 0.80, null, recent),
    ]),
  ];

  test('un catalogue par magasin, celui qui a le plus de produits d\'abord', () {
    final catalogs = StoreCatalog.calculate(sessions, now: now);
    expect([for (final c in catalogs) (c.storeName, c.products.length, c.bestCount)], [
      ('Carrefour', 5, 1),
      ('Leclerc', 4, 2),
    ]);
  });

  test('chaque produit est rangé selon ce qu\'il vaut ici, le plus gros écart d\'abord', () {
    final carrefour = StoreCatalog.forStore(sessions, 'Carrefour', now: now)!;
    expect(_names(carrefour, StoreProductStatus.best), ['Pain']);
    expect(_names(carrefour, StoreProductStatus.cheaperElsewhere), ['Café', 'Lait']);
    expect(_names(carrefour, StoreProductStatus.onlyHere), ['Jus']);
    expect(_names(carrefour, StoreProductStatus.stale), ['Riz']);

    final cafe = carrefour.withStatus(StoreProductStatus.cheaperElsewhere).first;
    expect((cafe.here.price, cafe.elsewhere!.storeName, cafe.gap), (5.00, 'Leclerc', 1.00));
    final pain = carrefour.withStatus(StoreProductStatus.best).single;
    expect(pain.elsewhere!.storeName, 'Leclerc');
    expect(pain.gap, closeTo(-0.10, 1e-9));
  });

  test('un prix ancien ailleurs ne compte pas : le produit n\'est à comparer nulle part', () {
    final riz = StoreCatalog.forStore(sessions, 'Leclerc', now: now)!
        .withStatus(StoreProductStatus.onlyHere)
        .single;
    expect((riz.name, riz.elsewhere), ('Riz', null));
  });

  test('le dernier prix du magasin, celui d\'un article pour une ligne de ticket', () {
    final before = DateTime(2026, 11, 1);
    final catalog = StoreCatalog.forStore([
      ScanSession(id: 'avant', date: before, items: [_item('Lait', 0.90, 'Lidl', before)]),
      ScanSession(id: 'ticket', type: 'ticket', date: recent, items: [
        _item('Lait', 2.10, 'Lidl', recent, quantity: 2, unit: 'x 1 L'),
      ]),
    ], 'Lidl', now: now)!;
    final lait = catalog.products.single;
    expect(lait.here.price, closeTo(1.05, 1e-9));
    expect(lait.here.unitPrice!.value, closeTo(1.05, 1e-9));
  });

  test('magasin sans aucun prix', () {
    expect(StoreCatalog.forStore(sessions, 'Aldi', now: now), isNull);
    expect(StoreCatalog.calculate(const []), isEmpty);
  });
}
