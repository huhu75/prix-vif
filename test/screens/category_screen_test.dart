// v2.8.0 : page Catégorie (dépôt réel) et lignes « Catégories » de l'onglet Produits
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:prix_vif/models.dart';
import 'package:prix_vif/models/product_category.dart';
import 'package:prix_vif/screens/category_screen.dart';
import 'package:prix_vif/screens/products_screen.dart';
import 'package:prix_vif/services/scan_repository.dart';
import 'package:prix_vif/theme.dart';

const _pates = ProductCategory(id: 'en:pastas', label: 'Pâtes');

ScannedItem _pasta(String id, String barcode, String name, double price, String store,
        {double? quantity, String? unit, String? nutriscore, int day = 10}) =>
    ScannedItem(
      id: id,
      name: name,
      brand: 'Marque',
      price: price,
      quantity: quantity,
      unit: unit,
      scanDate: DateTime(2026, 11, day),
      barcode: barcode,
      storeName: store,
      nutriscore: nutriscore,
    );

/// Coquillettes 500 g (1,00 € Leclerc, 0,90 € Lidl), Spaghetti 1 kg à 1,50 € (Nutri-Score A),
/// Penne sans contenance
List<ScanSession> _sessions() => [
      ScanSession(id: 's', date: DateTime(2026, 11, 10), items: [
        _pasta('1', 'a', 'Coquillettes', 1.00, 'Leclerc', quantity: 500, unit: 'g', nutriscore: 'c'),
        _pasta('2', 'a', 'Coquillettes', 0.90, 'Lidl', day: 11),
        _pasta('3', 'b', 'Spaghetti', 1.50, 'Leclerc', quantity: 1, unit: 'kg', nutriscore: 'a'),
        _pasta('4', 'c', 'Penne', 0.70, 'Aldi'),
      ]),
    ];

const _categories = {'bc_a': _pates, 'bc_b': _pates, 'bc_c': _pates};

void main() {
  testWidgets('page Catégorie : le moins cher au kg en tête, l\'écart des autres, sans contenance à la fin',
      (tester) async {
    Hive.init(Directory.systemTemp.createTempSync('prix_vif_category_page').path);
    final repository = ScanRepository();
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await repository.init();
      for (final session in _sessions()) {
        await repository.saveScan(session);
      }
      for (final entry in _categories.entries) {
        await repository.setProductCategory(entry.key, entry.value);
      }
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.theme,
        home: CategoryScreen(repository: repository, categoryId: 'en:pastas', categoryLabel: 'Pâtes'),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pump();
    addTearDown(() => tester.runAsync(Hive.deleteFromDisk));

    expect(find.text('PÂTES'), findsWidgets);
    expect(find.text('3 produits · 3 magasins\nDu moins cher au plus cher au kg'), findsOneWidget);

    double top(String key) => tester.getTopLeft(find.byKey(ValueKey('category_product_$key'))).dy;
    expect(top('bc_b'), lessThan(top('bc_a')));
    expect(top('bc_a'), lessThan(top('bc_c')));

    // Spaghetti le moins cher au kg, avec son Nutri-Score ; Coquillettes 20 % plus chères au kg (Lidl)
    expect(find.text('1,50 €/kg'), findsOneWidget);
    expect(find.text('le moins cher'), findsOneWidget);
    expect(find.text('1,80 €/kg'), findsOneWidget);
    expect(find.text('+20 % au kg'), findsOneWidget);
    expect(find.text('0,90 € chez Lidl · 2 magasins · Marque'), findsOneWidget);
    expect(find.text('NUTRI-SCORE '), findsNWidgets(2));

    // Penne : sans contenance, à la fin avec son prix
    expect(find.byKey(const ValueKey('category_without_contents')), findsOneWidget);
    expect(find.text('contenance ?'), findsOneWidget);
  });

  testWidgets('Produits › Catégories : une ligne par catégorie, le moins cher au kg, qui ouvre sa page',
      (tester) async {
    ProductCategory? opened;
    await tester.pumpWidget(MaterialApp(
      home: ProductsScreen(
        sessions: _sessions(),
        categories: _categories,
        initialFilter: ProductsFilter.categories,
        onProductTap: (_, _, {initialTabIndex = 0}) {},
        onCategoryTap: (category) => opened = category,
      ),
    ));

    expect(find.text('Pâtes'), findsOneWidget);
    expect(find.text('3 produits · '), findsOneWidget);
    expect(find.text('Spaghetti'), findsOneWidget);
    expect(find.text('1,50 €/kg'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('category_row_en:pastas')));
    expect(opened, _pates);

    // Tous : le prix au kg sous le prix le moins cher
    await tester.tap(find.byKey(const ValueKey('products_filter_all')));
    await tester.pump();
    expect(tester.widget<Text>(find.byKey(const ValueKey('product_row_unit_price_a'))).data, '1,80 €/kg');
  });
}
