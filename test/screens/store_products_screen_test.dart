// v2.14.0 : puce « Magasins » de Produits et page d'un magasin (dépôt réel)
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:prix_vif/models.dart';
import 'package:prix_vif/screens/product_detail_screen.dart';
import 'package:prix_vif/screens/products_screen.dart';
import 'package:prix_vif/screens/store_products_screen.dart';
import 'package:prix_vif/services/scan_repository.dart';
import 'package:prix_vif/theme.dart';

final _recent = DateTime(2026, 11, 28);

ScannedItem _item(String product, double price, String store, {DateTime? date}) => ScannedItem(
      id: '$product-$store',
      name: product,
      brand: 'Marque',
      price: price,
      scanDate: date ?? _recent,
      barcode: product.toLowerCase(),
      storeName: store,
    );

/// Lait, Pain et Café chez Leclerc (le moins cher pour Lait et Café) et chez
/// Carrefour ; Jus seulement et Riz (prix ancien) chez Carrefour ; Thé chez Lidl
List<ScanSession> _sessions() => [
      ScanSession(id: 's', date: _recent, items: [
        _item('Lait', 1.20, 'Carrefour'),
        _item('Lait', 1.00, 'Leclerc'),
        _item('Café', 5.00, 'Carrefour'),
        _item('Café', 4.00, 'Leclerc'),
        _item('Pain', 1.00, 'Carrefour'),
        _item('Pain', 1.10, 'Leclerc'),
        _item('Jus', 2.00, 'Carrefour'),
        _item('Riz', 0.50, 'Carrefour', date: DateTime(2026, 8, 1)),
        _item('Thé', 3.00, 'Lidl'),
      ]),
    ];

void main() {
  setUpAll(() async {
    await initializeDateFormatting('fr_FR', null);
  });

  void useTallScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 2000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  group('Produits › Magasins', () {
    String? opened;

    Widget stores({String query = ''}) => MaterialApp(
          theme: AppTheme.theme,
          home: ProductsScreen(
            sessions: _sessions(),
            initialFilter: ProductsFilter.stores,
            initialQuery: query,
            onProductTap: (_, _, {initialTabIndex = 0}) {},
            onStoreTap: (store) => opened = store,
          ),
        );

    testWidgets('une ligne par magasin, le plus rempli d\'abord, qui ouvre sa page', (tester) async {
      useTallScreen(tester);
      await tester.pumpWidget(stores());

      expect(find.text('Magasins 3'), findsOneWidget);
      double top(String store) => tester.getTopLeft(find.byKey(ValueKey('store_row_$store'))).dy;
      expect(top('Carrefour'), lessThan(top('Leclerc')));
      expect(top('Leclerc'), lessThan(top('Lidl')));
      expect(find.text('5 produits · 1 moins cher ici'), findsOneWidget);
      expect(find.text('3 produits · 2 moins chers ici'), findsOneWidget);
      expect(find.text('1 produit'), findsOneWidget);

      // 3 produits en commun : 7,20 € chez Carrefour, 6,10 € chez Leclerc
      Finder inRow(String store, String text) =>
          find.descendant(of: find.byKey(ValueKey('store_row_$store')), matching: find.text(text));
      expect(inRow('Leclerc', 'le moins cher'), findsOneWidget);
      expect(inRow('Carrefour', '+18 %'), findsOneWidget);
      expect(inRow('Carrefour', 'que Leclerc'), findsOneWidget);
      // Le détail du panier est là aussi, que Ma liste soit vide ou non
      expect(find.byKey(const ValueKey('shopping_basket_section')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('store_row_Carrefour')));
      expect(opened, 'Carrefour');
    });

    testWidgets('la recherche trouve un magasin par son nom ou par un de ses produits', (tester) async {
      useTallScreen(tester);
      await tester.pumpWidget(stores(query: 'lidl'));
      expect(find.byKey(const ValueKey('store_row_Lidl')), findsOneWidget);
      expect(find.byKey(const ValueKey('store_row_Leclerc')), findsNothing);
      expect(find.byKey(const ValueKey('shopping_basket_section')), findsNothing);

      await tester.enterText(find.byKey(const ValueKey('products_search')), 'cafe');
      await tester.pump();
      expect(find.byKey(const ValueKey('store_row_Leclerc')), findsOneWidget);
      expect(find.byKey(const ValueKey('store_row_Lidl')), findsNothing);
    });
  });

  group('Page d\'un magasin', () {
    late ScanRepository repository;

    Future<void> open(WidgetTester tester, String store) async {
      Hive.init(Directory.systemTemp.createTempSync('prix_vif_store_page').path);
      repository = ScanRepository();
      useTallScreen(tester);
      addTearDown(() => tester.runAsync(Hive.deleteFromDisk));
      await tester.runAsync(() async {
        await repository.init();
        for (final session in _sessions()) {
          await repository.saveScan(session);
        }
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.theme,
          home: StoreProductsScreen(repository: repository, storeName: store),
        ));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
    }

    testWidgets('tous les prix du magasin, rangés selon ce qu\'ils valent', (tester) async {
      await open(tester, 'Carrefour');

      expect(find.text('CARREFOUR'), findsWidgets);
      final texts = [
        'Le moins cher ici (1)',
        'Pain',
        'Moins cher ailleurs (2)',
        'Café',
        'Lait',
        'Pas encore comparé (1)',
        'Jus',
        'Prix ancien, à vérifier (1)',
        'Riz',
      ];
      final tops = [for (final text in texts) tester.getTopLeft(find.text(text)).dy];
      expect(tops, [...tops]..sort(), reason: 'dans cet ordre');

      // Le prix ici, et celui de l'autre magasin
      expect(find.text('5,00 €'), findsOneWidget);
      expect(find.text('+1,00 € ici'), findsOneWidget);
      expect(find.text('4,00 € chez Leclerc'), findsOneWidget);
      expect(find.text('1,10 € chez Leclerc'), findsOneWidget);
      // Relevé seulement chez Lidl
      expect(find.text('Thé'), findsNothing);
    });

    testWidgets('un produit ouvre sa fiche', (tester) async {
      await open(tester, 'Carrefour');
      await tester.tap(find.byKey(const ValueKey('store_product_bc_café')));
      // Chargement (vraies E/S) et animations de la fiche
      for (var i = 0; i < 10; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.byType(ProductDetailScreen), findsOneWidget);
    });

    testWidgets('magasin sans prix : une phrase', (tester) async {
      await open(tester, 'Aldi');
      expect(find.byKey(const ValueKey('store_page_empty')), findsOneWidget);
    });
  });
}
