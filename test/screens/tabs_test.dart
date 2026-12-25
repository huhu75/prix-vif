import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:prix_vif/analytics/analytics.dart';
import 'package:prix_vif/models.dart';
import 'package:prix_vif/models/product_category.dart';
import 'package:prix_vif/screens/my_list_screen.dart';
import 'package:prix_vif/screens/products_screen.dart';
import 'package:prix_vif/screens/profile_screen.dart';
import 'package:prix_vif/screens/stores_screen.dart';
import 'package:prix_vif/services/scan_repository.dart';

ScannedItem _item(String id, String product, double price, String store, DateTime date) => ScannedItem(
      id: id,
      name: product,
      brand: 'Marque',
      price: price,
      scanDate: date,
      barcode: product.toLowerCase(),
      storeName: store,
    );

/// Lait : 1,00 € puis 1,20 € chez Carrefour (+20 %), 0,99 € chez Leclerc
List<ScanSession> _sessions() {
  final now = DateTime.now();
  final weekAgo = now.subtract(const Duration(days: 7));
  return [
    ScanSession(id: 'avant', date: weekAgo, items: [
      _item('1', 'Lait', 1.00, 'Carrefour', weekAgo),
      _item('2', 'Beurre', 3.00, 'Carrefour', weekAgo),
    ]),
    ScanSession(id: 'carrefour', date: now, items: [
      _item('3', 'Lait', 1.20, 'Carrefour', now),
      _item('4', 'Beurre', 3.00, 'Carrefour', now),
    ]),
    ScanSession(id: 'leclerc', date: now, items: [_item('5', 'Lait', 0.99, 'Leclerc', now)]),
  ];
}

/// Chez Carrefour, trois produits relevés il y a 3 mois et cette semaine : seul
/// le pain a augmenté (2,00 € → 2,35 €). Chez Lidl, deux produits seulement.
List<ScanSession> _inflationSessions() {
  final before = DateTime(2026, 9, 3);
  final now = DateTime(2026, 11, 28);
  return [
    ScanSession(id: 'avant', date: before, items: [
      _item('1', 'Lait', 1.00, 'Carrefour', before),
      _item('2', 'Pain', 2.00, 'Carrefour', before),
      _item('3', 'Café', 4.00, 'Carrefour', before),
      _item('4', 'Lait', 0.90, 'Lidl', before),
      _item('5', 'Pain', 1.80, 'Lidl', before),
    ]),
    ScanSession(id: 'maintenant', date: now, items: [
      _item('6', 'Lait', 1.00, 'Carrefour', now),
      _item('7', 'Pain', 2.35, 'Carrefour', now),
      _item('8', 'Café', 4.00, 'Carrefour', now),
      _item('9', 'Lait', 0.90, 'Lidl', now),
      _item('10', 'Pain', 1.80, 'Lidl', now),
    ]),
  ];
}

/// Laisse les écritures Hive (vraies E/S) se terminer
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('fr_FR', null);
  });

  String? openedProduct;
  int? openedTab;
  void onProductTap(String id, String _, {int initialTabIndex = 0}) {
    openedProduct = id;
    openedTab = initialTabIndex;
  }

  group('Produits', () {
    Widget products(List<ScanSession> sessions, {ProductsFilter filter = ProductsFilter.all, String query = ''}) {
      openedProduct = null;
      openedTab = null;
      return MaterialApp(
        home: ProductsScreen(
          sessions: sessions,
          initialFilter: filter,
          initialQuery: query,
          onProductTap: onProductTap,
        ),
      );
    }

    testWidgets('une seule liste : chaque produit avec son magasin le moins cher, fiche sur Magasins', (tester) async {
      await tester.pumpWidget(products(_sessions()));

      for (final label in ['Tous 2', 'Magasins 2', 'En hausse 1', 'En baisse 0', 'Catégories 0']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      // Lait : 3 prix, 2 magasins, le moins cher chez Leclerc ; Beurre : un seul magasin
      expect(find.text('Marque · 3 prix · 2 magasins'), findsOneWidget);
      expect(find.text('chez Leclerc'), findsOneWidget);
      expect(find.text('Marque · 2 prix · 1 magasin'), findsOneWidget);

      await tester.tap(find.text('Lait'));
      expect((openedProduct, openedTab), ('lait', 2));
    });

    testWidgets('la recherche en bas filtre la liste (accents, magasin)', (tester) async {
      await tester.pumpWidget(products(_sessions()));
      await tester.enterText(find.byKey(const ValueKey('products_search')), 'beur');
      await tester.pump();
      expect(find.text('Beurre'), findsOneWidget);
      expect(find.text('Lait'), findsNothing);

      await tester.enterText(find.byKey(const ValueKey('products_search')), 'leclerc');
      await tester.pump();
      expect(find.text('Lait'), findsOneWidget);
      expect(find.text('Beurre'), findsNothing);

      await tester.enterText(find.byKey(const ValueKey('products_search')), 'xyz');
      await tester.pump();
      expect(find.text('Aucun produit ne correspond à « xyz ».'), findsOneWidget);
    });

    testWidgets('recherche déjà remplie (raccourci de catégorie de l\'accueil)', (tester) async {
      await tester.pumpWidget(products(_sessions(), query: 'lait'));
      expect(find.text('Lait'), findsOneWidget);
      expect(find.text('Beurre'), findsNothing);
    });

    testWidgets('En hausse : avant / après, magasin moins cher, fiche sur Évolution', (tester) async {
      await tester.pumpWidget(products(_sessions(), filter: ProductsFilter.increases));

      expect(find.text('+20 %'), findsOneWidget);
      expect(find.text('1,20 € chez Carrefour (avant 1,00 €)'), findsOneWidget);
      expect(find.text('Moins cher chez Leclerc : 0,99 €'), findsOneWidget);

      await tester.tap(find.text('Lait'));
      expect((openedProduct, openedTab), ('lait', 1));

      await tester.tap(find.byKey(const ValueKey('products_filter_decreases')));
      await tester.pump();
      expect(find.text('Aucune baisse depuis tes derniers achats.'), findsOneWidget);
    });

    testWidgets('En hausse : « Ton inflation » par magasin, le détail d\'un tap, la fiche sur Évolution', (tester) async {
      await tester.pumpWidget(products(_inflationSessions(), filter: ProductsFilter.increases));

      // Carrefour : 7,00 € → 7,35 € ; Lidl n'a que deux produits relevés deux fois
      expect(find.text('Ton inflation'), findsOneWidget);
      expect(find.text('Les 3 mêmes produits\n7,00 € → 7,35 €'), findsOneWidget);
      expect(find.text('en 3 mois'), findsOneWidget);
      expect(find.text('Pas encore assez de produits relevés deux fois : Lidl.'), findsOneWidget);
      final card = find.byKey(const ValueKey('inflation_card'));
      expect(find.descendant(of: card, matching: find.text('+5 %')), findsOneWidget);

      // Le détail : ce qui pèse le plus d'abord, puis se replie
      expect(find.byKey(const ValueKey('inflation_product_pain')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('inflation_store_Carrefour')));
      await tester.pump();
      expect(find.text('2,00 € → 2,35 €'), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('+0,35 €')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('même prix')), findsNWidgets(2));
      await tester.tap(find.byKey(const ValueKey('inflation_product_pain')));
      expect((openedProduct, openedTab), ('pain', 1));
      await tester.tap(find.byKey(const ValueKey('inflation_store_Carrefour')));
      await tester.pump();
      expect(find.byKey(const ValueKey('inflation_product_pain')), findsNothing);

      // Ni pendant une recherche, ni avec les autres puces
      await tester.enterText(find.byKey(const ValueKey('products_search')), 'pain');
      await tester.pump();
      expect(card, findsNothing);
      await tester.enterText(find.byKey(const ValueKey('products_search')), '');
      await tester.pump();
      expect(card, findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('products_filter_all')));
      await tester.pump();
      expect(card, findsNothing);
    });

    testWidgets('En hausse : pas assez de relevés, ce qu\'il faut pour voir son inflation', (tester) async {
      await tester.pumpWidget(products(_sessions(), filter: ProductsFilter.increases));
      expect(find.text('Ton inflation'), findsNothing);
      expect(find.byKey(const ValueKey('inflation_not_conclusive')), findsOneWidget);
      // Après la liste des hausses, qui passe d'abord
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('inflation_not_conclusive'))).dy,
        greaterThan(tester.getTopLeft(find.text('+20 %')).dy),
      );
    });

    testWidgets('Catégories : toutes les marques d\'une catégorie', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: ProductsScreen(
          sessions: _sessions(),
          categories: const {'bc_lait': ProductCategory(id: 'en:milks', label: 'Laits')},
          initialFilter: ProductsFilter.categories,
          onProductTap: onProductTap,
        ),
      ));
      expect(find.text('Laits'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('products_filter_all')));
      await tester.pump();
      expect(find.text('Beurre'), findsOneWidget);
    });

    testWidgets('sans scan : état vide, sans puces', (tester) async {
      await tester.pumpWidget(products(const []));
      expect(find.text('Aucune donnée'), findsOneWidget);
      expect(find.byKey(const ValueKey('products_filter_all')), findsNothing);
    });
  });

  testWidgets('Ma liste : liste vide = le panier habituel (où faire ses courses)', (tester) async {
    openedProduct = null;
    Hive.init(Directory.systemTemp.createTempSync('prix_vif_tabs_list').path);
    final repository = ScanRepository();
    await tester.runAsync(() async => repository.init());
    await tester.pumpWidget(MaterialApp(
      home: MyListScreen(sessions: _sessions(), onProductTap: onProductTap, repository: repository),
    ));
    await tester.pumpAndSettle();

    expect(find.text('Où faire mes courses ?'), findsOneWidget);
    expect(find.text('Ce que chaque magasin a de moins cher'), findsOneWidget);
    await tester.tap(find.text('Lait').first);
    expect((openedProduct, openedTab), ('lait', 2));
    await tester.runAsync(() => Hive.deleteFromDisk());
  });

  group('Profil', () {
    late ScanRepository repository;

    setUp(() async {
      Hive.init(Directory.systemTemp.createTempSync('prix_vif_profile_test').path);
      repository = ScanRepository();
      await repository.init();
      for (final session in _sessions()) {
        await repository.saveScan(session);
      }
    });

    tearDown(() async {
      await Hive.deleteFromDisk();
    });

    testWidgets('tes relevés, l\'historique et les données de démo', (tester) async {
      var history = 0;
      final sessions = [..._sessions(), ...ScanSession.demoSessions.take(1)];
      await tester.pumpWidget(MaterialApp(
        home: ProfileScreen(
          sessions: sessions,
          repository: repository,
          onOpenHistory: () => history++,
          onChanged: () async {},
        ),
      ));

      expect(find.text('Tes relevés'), findsOneWidget);
      expect(find.text('prix relevés'), findsOneWidget);
      expect(find.byKey(const ValueKey('profile_remove_demo')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('profile_history')));
      expect(history, 1);
    });

    testWidgets('Mes magasins : renommer un magasin partout', (tester) async {
      var changed = 0;
      await tester.pumpWidget(MaterialApp(
        home: StoresScreen(repository: repository, onChanged: () async => changed++),
      ));
      expect(find.byKey(const ValueKey('store_row_Carrefour')), findsOneWidget);

      await tester.runAsync(() => tester.tap(find.byKey(const ValueKey('store_row_Carrefour'))));
      await _settle(tester);
      expect(find.text('4 prix relevés'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('store_rename')));
      await _settle(tester);
      await tester.enterText(find.byKey(const ValueKey('store_name_input')), 'Carrefour Market');
      await tester.tap(find.byKey(const ValueKey('store_name_confirm')));
      await _settle(tester);

      expect(repository.countStoreArticles('Carrefour Market'), 4);
      expect(changed, 1);
      expect(find.byKey(const ValueKey('store_row_Carrefour Market')), findsOneWidget);
      expect(find.byKey(const ValueKey('store_row_Carrefour')), findsNothing);
    });
  });

  test('ProductStorePrices.calculate identifie magasin le moins cher et écart', () {
    final t0 = DateTime(2026, 11, 2);
    ScanSession session(String id, String store, double price) => ScanSession(id: id, date: t0, storeName: store, items: [
          ScannedItem(
            id: '${id}_1',
            name: 'Pâte à Tartiner',
            brand: 'Nocciolata',
            barcode: '8001234567890',
            price: price,
            scanDate: t0,
            storeName: store,
          ),
        ]);

    final item = ProductStorePrices.calculate([session('a', 'Leclerc', 3.20), session('b', 'Monoprix', 4.10)]).single;
    expect((item.cheapest.storeName, item.cheapest.price), ('Leclerc', 3.20));
    expect((item.mostExpensive.storeName, item.mostExpensive.price), ('Monoprix', 4.10));
    expect(item.priceDiff, closeTo(0.90, 0.001));
    expect(item.savingPercent, closeTo(21.95, 0.1));
    expect(item.hasPriceDifference, isTrue);
  });
}
