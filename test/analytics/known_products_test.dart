import 'package:flutter_test/flutter_test.dart';
import 'package:prix_vif/analytics/analytics.dart';
import 'package:prix_vif/models.dart';

ScanSession _scan(String id, int day, ScannedItem item, {String type = 'barcode'}) =>
    ScanSession(id: id, date: DateTime(2026, 11, day), storeName: item.storeName, type: type, items: [item]);

ScannedItem _item(String id, String name, double price, String store, int day,
        {String? barcode, String? brand, double? quantity, String? unit}) =>
    ScannedItem(
      id: id,
      name: name,
      brand: brand,
      price: price,
      quantity: quantity,
      unit: unit,
      scanDate: DateTime(2026, 11, day),
      barcode: barcode,
      storeName: store,
    );

void main() {
  // Un biscuit inconnu d'Open Food Facts : scanné sans nom, puis nommé ;
  // acheté aussi en lot sur un ticket. Des bananes sans code-barres.
  final sessions = [
    _scan('a', 2, _item('a', placeholderProductName('761'), 1.90, 'Lidl', 2, barcode: '761')),
    _scan('b', 5, _item('b', 'Sablés de Retz', 2.10, 'Carrefour', 5, barcode: '761', brand: 'Marque inconnue', quantity: 250, unit: 'g')),
    _scan('c', 9, _item('c', 'SABLES RETZ', 4.20, 'Carrefour', 9, barcode: '761', quantity: 2, unit: 'x 250 g'), type: 'ticket'),
    _scan('d', 7, _item('d', 'Bananes', 1.99, 'Lidl', 7, brand: 'Bio Village')),
    _scan('e', 8, _item('e', placeholderProductName('99887766'), 0.80, 'Aldi', 8, barcode: '99887766')),
  ];

  test('noms par défaut : pas un vrai nom', () {
    expect(isPlaceholderProductName('Produit scanné (761)'), isTrue);
    expect(isPlaceholderProductName('Produit inconnu'), isTrue);
    expect(isPlaceholderProductName(' '), isTrue);
    expect(isPlaceholderProductName('Sablés de Retz'), isFalse);
  });

  test('knownProductFor : le dernier vrai nom, la contenance d\'un scan, le moins cher', () {
    final sables = knownProductFor(sessions, 'bc_761')!;
    expect(sables.name, 'SABLES RETZ', reason: 'le ticket est le plus récent et porte un vrai nom');
    expect(sables.brand, isNull, reason: '« Marque inconnue » ne compte pas');
    expect((sables.quantity, sables.unit), (250.0, 'g'), reason: 'pas le lot de 2 du ticket');
    expect((sables.cheapest?.storeName, sables.cheapest?.price), ('Lidl', 1.90));
    expect(sables.stores, ['Lidl', 'Carrefour']);
    expect(sables.barcode, '761');
    expect(sables.isNamed, isTrue);

    final unnamed = knownProductFor(sessions, 'bc_99887766')!;
    expect(unnamed.isNamed, isFalse);
    expect(knownProductFor(sessions, 'bc_000'), isNull);
  });

  test('knownProducts : un par produit, les plus récents d\'abord', () {
    final products = knownProducts(sessions);
    expect(products.map((p) => p.key), ['bc_761', 'bc_99887766', 'name_bananes_bio village']);
    expect(products.last.barcode, isNull);
  });

  test('searchKnownProducts : par nom, marque, magasin ou code-barres', () {
    final products = knownProducts(sessions);
    expect(searchKnownProducts(products, 'banane').map((p) => p.name), ['Bananes']);
    expect(searchKnownProducts(products, 'sables').map((p) => p.key), ['bc_761']);
    expect(searchKnownProducts(products, 'bio village').map((p) => p.name), ['Bananes']);
    expect(searchKnownProducts(products, '8877').map((p) => p.key), ['bc_99887766'], reason: 'sans nom : par son code');
    expect(searchKnownProducts(products, 'aldi'), isEmpty, reason: 'un produit sans nom ne sort pas par son magasin');
    expect(searchKnownProducts(products, ''), isEmpty);
    expect(searchKnownProducts(products, 'lidl', limit: 1).length, 1);
  });
}
