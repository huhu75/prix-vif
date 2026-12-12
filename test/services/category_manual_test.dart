import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:prix_vif/analytics/analytics.dart';
import 'package:prix_vif/models.dart';
import 'package:prix_vif/models/product_category.dart';
import 'package:prix_vif/services/category_service.dart';
import 'package:prix_vif/services/product_analysis_service.dart';
import 'package:prix_vif/services/scan_repository.dart';
import 'package:prix_vif/services/open_food_facts_service.dart';

// Vérification de bout en bout : catégorie manuelle écrite à la main, lue
// partout à la place de la catégorie Open Food Facts.
void main() {
  late ScanRepository repository;

  setUp(() async {
    Hive.init(Directory.systemTemp.createTempSync('prix_vif_catman').path);
    repository = ScanRepository();
    await repository.init();
    await repository.saveScan(ScanSession(
      id: 's1',
      date: DateTime(2026, 11, 1),
      items: [ScannedItem(
        id: 'a',
        name: 'Lait demi-écrémé',
        brand: 'Lactel',
        price: 1.20,
        scanDate: DateTime(2026, 11, 1),
        barcode: 'lait',
        storeName: 'Carrefour',
      )],
    ));
  });

  tearDown(() async => Hive.deleteFromDisk());

  test('catégorie manuelle prioritaire partout, jamais écrasée par OFF', () async {
    final sessions = await repository.getAllScans();

    // 1. Catégorie OFF enregistrée (comme au scan)
    await repository.setProductCategory('bc_lait', const ProductCategory(id: 'en:milks', label: 'Laits'));
    var stats = DashboardStats.fromSessions(sessions, categories: repository.getAllProductCategories());
    expect(stats.categoryGroups.map((g) => g.category.label), ['Laits']);
    expect(stats.categoryOf(stats.productPrices.single)!.label, 'Laits');

    // 2. L'utilisateur écrit sa propre catégorie
    await repository.setProductCategory('bc_lait', ProductCategory.custom('Mes laits à moi'));
    expect(repository.getProductCategory('bc_lait')!.manual, isTrue);
    expect(repository.getKnownCategories().map((c) => c.label), ['Mes laits à moi']);

    // 3. Les agrégats (accueil, puce Catégories) lisent la catégorie manuelle
    stats = DashboardStats.fromSessions(sessions, categories: repository.getAllProductCategories());
    expect(stats.categoryGroups.map((g) => g.category.label), ['Mes laits à moi']);
    expect(stats.categoryOf(stats.productPrices.single)!.id, 'perso:mes-laits-a-moi');

    // 4. La fiche produit lit la catégorie manuelle
    final data = await ProductAnalysisService(repository, lookupBarcode: (_) async => null)
        .load('lait', 'Lait demi-écrémé');
    expect(data.category!.label, 'Mes laits à moi');

    // 5. Open Food Facts ne la remplace pas (même avec une fiche OFF catégorisée)
    final off = OFFProduct(
      barcode: 'lait',
      name: 'Lait demi-écrémé',
      brand: 'Lactel',
      categories: const ['Milks'],
      allergens: const [],
      nutrientLevels: const {},
      nutriments: const {},
      categoryId: 'en:milks',
    );
    final kept = await CategoryService(repository).applyFromProduct('lait', off);
    expect(kept!.label, 'Mes laits à moi');
    expect(repository.getProductCategory('bc_lait')!.label, 'Mes laits à moi');
  });
}
