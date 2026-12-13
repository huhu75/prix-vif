import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:prix_vif/analytics/analytics.dart';
import 'package:prix_vif/models.dart';
import 'package:prix_vif/models/product_category.dart';
import 'package:prix_vif/screens/product_detail_screen.dart';
import 'package:prix_vif/screens/scan_result_screen.dart';
import 'package:prix_vif/screens/scan_screen.dart';
import 'package:prix_vif/services/open_food_facts_service.dart';
import 'package:prix_vif/services/product_analysis_service.dart';
import 'package:prix_vif/services/scan_repository.dart';
import 'package:prix_vif/theme.dart';

import '../helpers/app_test_helpers.dart';

Future<void> _settleIo(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

OFFProduct _off(String barcode, String name, String nutriscore, {String brand = 'Marque'}) => OFFProduct(
      barcode: barcode,
      name: name,
      brand: brand,
      nutriscore: nutriscore,
      categories: const ['Pâtes à tartiner'],
      quantity: 400,
      unit: 'g',
      allergens: const [],
      nutrientLevels: const {},
      nutriments: const {},
      categoryId: 'en:spreads',
    );

void main() {
  setUpAll(() async {
    await initializeDateFormatting('fr_FR', null);
  });

  group('ProductDetailScreen - Mieux choisir', () {
    late ScanRepository repository;
    const spreads = ProductCategory(id: 'en:spreads', label: 'Pâtes à tartiner');

    setUp(() async {
      Hive.init(Directory.systemTemp.createTempSync('prix_vif_healthier_detail').path);
      repository = ScanRepository();
      await repository.init();
      await repository.saveScan(ScanSession(id: 's1', date: DateTime(2026, 11, 20), storeName: 'Leclerc', items: [
        ScannedItem(
          id: 'a1',
          name: 'Pâte choco E',
          brand: 'Ferrero',
          price: 3.50,
          quantity: 400,
          unit: 'g',
          scanDate: DateTime(2026, 11, 20),
          barcode: '111',
          storeName: 'Leclerc',
          nutriscore: 'e',
        ),
        ScannedItem(
          id: 'a2',
          name: 'Pâte foyer C',
          brand: 'Nocciolata',
          price: 2.90,
          quantity: 400,
          unit: 'g',
          scanDate: DateTime(2026, 11, 20),
          barcode: '222',
          storeName: 'Leclerc',
          nutriscore: 'c',
        ),
        ScannedItem(
          id: 'a3',
          name: 'Biscuit C',
          brand: 'LU',
          price: 1.80,
          quantity: 200,
          unit: 'g',
          scanDate: DateTime(2026, 11, 20),
          barcode: '333',
          storeName: 'Leclerc',
          nutriscore: 'c',
        ),
      ]));
      await repository.setProductCategory('bc_111', spreads);
      await repository.setProductCategory('bc_222', spreads);
    });

    tearDown(() async {
      await Hive.deleteFromDisk();
    });

    testWidgets('affiche 1 équivalent du foyer avec prix puis 2 Open Food Facts (+ Ma liste)', (tester) async {
      var changedCalls = 0;
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.runAsync(() async {
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.theme,
          home: ProductDetailScreen(
            repository: repository,
            productId: '111',
            productName: 'Pâte choco E',
            analysisService: ProductAnalysisService(
              repository,
              lookupBarcode: (code) async => code == '111' ? _off('111', 'Pâte choco E', 'e', brand: 'Ferrero') : null,
            ),
            categorySearch: (_) async => [
              _off('222', 'Pâte foyer C', 'c', brand: 'Nocciolata'), // déjà scanné → ignoré
              _off('444', 'Purée de noisettes A', 'a', brand: 'Jean Hervé'),
              _off('555', 'Pâte sans sucre B', 'b', brand: 'Rigoni'),
              _off('666', 'Pâte classique C', 'c', brand: 'Autre'),
            ],
            onChanged: () async => changedCalls++,
          ),
        ));
        await Future<void>.delayed(const Duration(milliseconds: 120));
      });
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      final healthierSection = find.byKey(const ValueKey('product_healthier_section'));
      expect(find.text('Mieux choisir'), findsOneWidget);
      expect(find.byKey(const ValueKey('healthier_eq_bc_222')), findsOneWidget);
      expect(
        find.descendant(of: healthierSection, matching: find.textContaining('2,90 € chez Leclerc')),
        findsOneWidget,
      );

      // 2 équivalents OFF (les meilleurs : A et B) avec « Prix pas encore relevé » + « + Ma liste »
      expect(find.byKey(const ValueKey('healthier_eq_bc_444')), findsOneWidget);
      expect(find.byKey(const ValueKey('healthier_eq_bc_555')), findsOneWidget);
      expect(find.byKey(const ValueKey('healthier_eq_bc_666')), findsNothing);
      expect(find.text('Prix pas encore relevé'), findsNWidgets(2));
      expect(find.text('+ Ma liste'), findsNWidgets(2));

      // Ajouter le produit OFF à Ma liste
      final addChip = find.byKey(const ValueKey('healthier_eq_add_bc_444'));
      await tester.ensureVisible(addChip);
      await tester.tap(addChip);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('AJOUTER À MA LISTE'), findsOneWidget);
      debugPrint('DEBUG 1: tapping plus');
      await tester.tap(find.byKey(const ValueKey('list_qty_plus')));
      await tester.pump();
      debugPrint('DEBUG 2: tapping confirm');
      await tester.tap(find.byKey(const ValueKey('list_qty_confirm')));
      await tester.pump();
      debugPrint('DEBUG 3: settling');
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump();
      debugPrint('DEBUG 4: checking changedCalls=$changedCalls');

      expect(changedCalls, 1);
      expect(repository.shoppingListQuantity('bc_444'), 2);
      expect(find.text('Liste ×2'), findsOneWidget);
    });

    testWidgets('n\'affiche pas « Mieux choisir » pour un Nutri-Score C', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.runAsync(() async {
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.theme,
          home: ProductDetailScreen(
            repository: repository,
            productId: '333',
            productName: 'Biscuit C',
            analysisService: ProductAnalysisService(repository, lookupBarcode: (_) async => null),
            categorySearch: (_) async => throw Exception('ne doit pas appeler OFF'),
          ),
        ));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Mieux choisir'), findsNothing);
    });

    testWidgets('hors-ligne : affiche un message clair quand aucun équivalent local', (tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.runAsync(() async {
        // Retire l'autre produit du foyer de la catégorie pour n'avoir aucun équivalent local
        await repository.deleteProduct('222');
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.theme,
          home: ProductDetailScreen(
            repository: repository,
            productId: '111',
            productName: 'Pâte choco E',
            analysisService: ProductAnalysisService(repository, lookupBarcode: (_) async => null),
            categorySearch: (_) async => throw const OFFSearchUnavailableException('en:spreads'),
          ),
        ));
        await Future<void>.delayed(const Duration(milliseconds: 100));
      });
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));

      expect(find.text('Mieux choisir'), findsOneWidget);
      expect(find.textContaining('Connexion requise'), findsOneWidget);
    });
  });

  group('ScanResultScreen & ScanScreen - version courte', () {
    testWidgets('ScanResultScreen affiche la version courte pour D/E et cache pour B', (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final added = <(String, double)>[];
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.theme,
        home: ScanResultScreen(
          barcode: '111',
          product: _off('111', 'Biscuit D', 'd'),
          healthierEquivalents: const [
            HealthierEquivalent(
              productKey: 'bc_222',
              productId: '222',
              name: 'Biscuit avoine B',
              nutriscore: 'b',
              source: EquivalentSource.household,
              price: 1.75,
              storeName: 'Lidl',
            ),
            HealthierEquivalent(
              productKey: 'bc_444',
              productId: '444',
              name: 'Galettes A',
              nutriscore: 'a',
              source: EquivalentSource.openFoodFacts,
              barcode: '444',
            ),
          ],
          onAddEquivalentToList: (eq, q) async => added.add((eq.name, q)),
        ),
      ));
      await tester.pump();

      expect(find.byKey(const ValueKey('scan_result_healthier_equivalents')), findsOneWidget);
      expect(find.text('Mieux choisir'), findsOneWidget);
      expect(find.text('Mieux que D'), findsOneWidget);
      expect(find.text('1,75 € chez Lidl'), findsOneWidget);
      expect(find.text('Prix pas encore relevé'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('scan_healthier_add_bc_444')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const ValueKey('list_qty_confirm')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      expect(added, [('Galettes A', 1.0)]);
      expect(find.text('Liste ×1'), findsOneWidget);

      // Nutri-Score B : rien d'affiché
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.theme,
        home: ScanResultScreen(
          key: const ValueKey('scan_result_b'),
          barcode: '222',
          product: _off('222', 'Biscuit B', 'b'),
          healthierEquivalents: const [
            HealthierEquivalent(
              productKey: 'bc_444',
              productId: '444',
              name: 'Galettes A',
              nutriscore: 'a',
              source: EquivalentSource.openFoodFacts,
            ),
          ],
        ),
      ));
      await tester.pump();
      expect(find.byKey(const ValueKey('scan_result_healthier_equivalents')), findsNothing);
    });
  });

  group('ScanScreen - Mieux choisir', () {
    late ScanRepository repository;

    setUp(() async {
      mockPluginChannels();
      useTallTestScreen();
      Hive.init(Directory.systemTemp.createTempSync('prix_vif_scan_healthier').path);
      repository = ScanRepository();
      await repository.init();
      const spreads = ProductCategory(id: 'en:spreads', label: 'Pâtes à tartiner');
      await repository.setProductCategory('bc_111', spreads);
    });

    tearDown(() async {
      resetTestScreen();
      await Hive.deleteFromDisk();
    });

    testWidgets('ScanScreen charge les équivalents OFF au scan d\'un produit E et ajoute à Ma liste', (tester) async {
      await tester.pumpWidget(MaterialApp(
        theme: AppTheme.theme,
        home: ScanScreen(
          repository: repository,
          lookupBarcode: (_) async => _off('111', 'Nutella', 'e', brand: 'Ferrero'),
          searchCategory: (_) async => [
            _off('999', 'Purée noisettes A', 'a', brand: 'Jean Hervé'),
          ],
        ),
      ));
      await _settleIo(tester);

      final scanner = tester.state<ScanScreenState>(find.byType(ScanScreen));
      await tester.runAsync(() async {
        scanner.handleBarcode('111');
      });
      await _settleIo(tester);

      expect(find.byType(ScanResultScreen), findsOneWidget);
      expect(find.byKey(const ValueKey('scan_result_healthier_equivalents')), findsOneWidget);
      expect(find.text('Purée noisettes A'), findsOneWidget);
      expect(find.text('Prix pas encore relevé'), findsOneWidget);

      final addChip = find.byKey(const ValueKey('scan_healthier_add_bc_999'));
      await tester.ensureVisible(addChip);
      await tester.tap(addChip);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.runAsync(() => tester.tap(find.byKey(const ValueKey('list_qty_confirm'))));
      await _settleIo(tester);

      expect(repository.shoppingListQuantity('bc_999'), 1);
      // Referme Résultat du scan proprement avant le tearDown Hive
      await tester.tap(find.byKey(const ValueKey('scan_result_skip')));
      await _settleIo(tester);
    });
  });
}
