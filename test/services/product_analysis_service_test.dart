import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:prix_vif/analytics/analytics.dart';
import 'package:prix_vif/models.dart';
import 'package:prix_vif/models/product_category.dart';
import 'package:prix_vif/screens/product_detail_screen.dart';
import 'package:prix_vif/services/product_analysis_service.dart';
import 'package:prix_vif/services/scan_repository.dart';

ScannedItem _milk(String id, String name, double price, String store, int day, {String? barcode}) => ScannedItem(
      id: id,
      name: name,
      brand: 'Candia',
      price: price,
      quantity: 1,
      unit: 'L',
      scanDate: DateTime(2026, 11, day),
      barcode: barcode,
      storeName: store,
      categories: const ['Milks'],
    );

void main() {
  late ScanRepository repository;
  late ProductAnalysisService service;

  setUpAll(() async {
    await initializeDateFormatting('fr_FR', null);
  });

  setUp(() async {
    Hive.init(Directory.systemTemp.createTempSync('prix_vif_detail').path);
    repository = ScanRepository();
    await repository.init();
    // Pas de réseau dans les tests : Open Food Facts ne répond jamais
    service = ProductAnalysisService(repository, lookupBarcode: (_) async => null);

    await repository.saveScan(ScanSession(id: 's1', date: DateTime(2026, 11, 1), items: [
      _milk('a', 'Lait', 1.20, 'Carrefour', 1, barcode: 'lait'),
      _milk('b', 'Lait Bio', 1.60, 'Carrefour', 1, barcode: 'bio'),
    ]));
    await repository.saveScan(ScanSession(id: 's2', date: DateTime(2026, 11, 8), items: [
      _milk('c', 'Lait', 1.30, 'Carrefour', 8, barcode: 'lait'),
      _milk('d', 'Lait', 1.10, 'Leclerc', 8, barcode: 'lait'),
    ]));
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
  });

  test('analyse locale : historique et magasins', () {
    final analysis = service.buildAnalysis('lait', 'Lait');

    expect(analysis.priceHistoryByStore.keys.toSet(), {'Carrefour', 'Leclerc'});
    expect(analysis.priceHistoryByStore['Carrefour']!.pricePoints.map((p) => p.price), [1.20, 1.30]);
    expect(analysis.storeComparison.cheapestStore!.storeName, 'Leclerc');
    expect(analysis.storeComparison.storePrices['Carrefour']!.averagePrice, closeTo(1.25, 0.001));
  });

  test('sans Open Food Facts, la fiche est reconstituée depuis l\'article enregistré', () async {
    final data = await service.load('lait', 'Lait');
    expect(data.offProduct!.name, 'Lait');
    expect(data.offProduct!.brand, 'Candia');
  });

  test('conseil d\'achat par magasin et produits de la même catégorie', () async {
    const laits = ProductCategory(id: 'en:milks', label: 'Laits');
    await repository.setProductCategory('bc_lait', laits);
    await repository.setProductCategory('bc_bio', laits);

    final data = await service.load('lait', 'Lait');
    expect(data.productKey, 'bc_lait');
    expect(data.category, laits);
    // Lait : 1.30 € chez Carrefour, 1.10 € chez Leclerc
    expect(data.adviceByStore['Leclerc']!.verdict, AdviceVerdict.recommended);
    expect(data.adviceByStore['Carrefour']!.verdict, AdviceVerdict.discouraged);
    expect(data.adviceByStore['Carrefour']!.cheaperElsewhere!.storeName, 'Leclerc');
    expect(data.categoryGroup!.offers.map((o) => o.name).toSet(), {'Lait', 'Lait Bio'});
    expect(data.categoryGroup!.cheapest!.storeName, 'Leclerc');
  });

  testWidgets('la fiche produit tient sur une page : magasins, évolution, catégorie, infos', (tester) async {
    await tester.runAsync(() async {
      // Vraies écritures Hive : hors de l'horloge simulée du test
      await repository.setProductCategory('bc_lait', const ProductCategory(id: 'en:milks', label: 'Laits'));
      await repository.setProductCategory('bc_bio', const ProductCategory(id: 'en:milks', label: 'Laits'));
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      await tester.pumpWidget(MaterialApp(
        home: ProductDetailScreen(
          repository: repository,
          productId: 'lait',
          productName: 'Lait',
          analysisService: service,
        ),
      ));
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    addTearDown(tester.view.reset);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('LAIT'), findsOneWidget);
    // Plus d'onglets ni de menu ⋮ : une seule page
    expect(find.byType(TabBar), findsNothing);
    expect(find.byKey(const ValueKey('product_actions')), findsNothing);

    // Où l'acheter : Leclerc le moins cher, Carrefour à éviter (+0.20 €)
    expect(find.text('Où l\'acheter ? 2 magasins comparés'), findsOneWidget);
    expect(find.textContaining('Le moins cher · vas-y'), findsOneWidget);
    expect(find.textContaining('À éviter · +0.20 €'), findsOneWidget);

    // Évolution du prix et catégorie sur la même page
    expect(find.text('Évolution du prix'), findsOneWidget);
    expect(find.text('Moins cher dans la catégorie'), findsOneWidget);
    expect(find.text('Laits'), findsWidgets);
    expect(find.textContaining('Lait Bio'), findsOneWidget);

    // En bas : Ajouter un prix et Modifier
    expect(find.byKey(const ValueKey('add_store_price')), findsOneWidget);
    expect(find.byKey(const ValueKey('product_edit')), findsOneWidget);
  });
}
