import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:prix_vif/services/scan_repository.dart';

void main() {
  late ScanRepository repository;

  setUp(() async {
    Hive.init(Directory.systemTemp.createTempSync('prix_vif_list').path);
    repository = ScanRepository();
    await repository.init();
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
  });

  test('liste vide au départ', () {
    expect(repository.getShoppingList(), isEmpty);
    expect(repository.shoppingListQuantity('bc_123'), isNull);
  });

  test('addToShoppingList ajoute avec la bonne clé produit', () async {
    final item = await repository.addToShoppingList(
      productId: '3017620422003',
      name: 'Lessive Ariel',
      brand: 'Ariel',
      imageUrl: 'https://img',
      barcode: '3017620422003',
      quantity: 2,
    );
    expect(item.productKey, 'bc_3017620422003');
    expect(item.quantity, 2);
    expect(repository.getShoppingList().map((i) => i.productKey), ['bc_3017620422003']);
    expect(repository.shoppingListQuantity('bc_3017620422003'), 2);
  });

  test('clé name_ quand pas de code-barres', () async {
    final item = await repository.addToShoppingList(productId: 'Pain', name: 'Pain', brand: 'Boulangerie');
    expect(item.productKey, 'name_pain_boulangerie');
  });

  test('ajouter deux fois le même produit met à jour la quantité', () async {
    await repository.addToShoppingList(productId: '123', name: 'Lait', barcode: '123', quantity: 1);
    await repository.addToShoppingList(productId: '123', name: 'Lait', barcode: '123', quantity: 6);
    final list = repository.getShoppingList();
    expect(list.length, 1);
    expect(list.single.quantity, 6);
  });

  test('setShoppingListQuantity change la quantité, <= 0 retire', () async {
    await repository.addToShoppingList(productId: '123', name: 'Lait', barcode: '123', quantity: 1);
    await repository.setShoppingListQuantity('bc_123', 4);
    expect(repository.shoppingListQuantity('bc_123'), 4);
    await repository.setShoppingListQuantity('bc_123', 0);
    expect(repository.shoppingListQuantity('bc_123'), isNull);
    expect(repository.getShoppingList(), isEmpty);
  });

  test('removeFromShoppingList et clearShoppingList', () async {
    await repository.addToShoppingList(productId: '123', name: 'Lait', barcode: '123');
    await repository.addToShoppingList(productId: '456', name: 'Pain', barcode: '456');
    await repository.removeFromShoppingList('bc_123');
    expect(repository.getShoppingList().map((i) => i.productKey), ['bc_456']);
    await repository.clearShoppingList();
    expect(repository.getShoppingList(), isEmpty);
  });
}
