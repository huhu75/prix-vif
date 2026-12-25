// Lignes de ticket de plusieurs articles, avec le vrai dépôt : la fiche produit
// montre le prix d'un article, la session garde le prix payé (v2.13.1).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:prix_vif/models.dart';
import 'package:prix_vif/services/product_analysis_service.dart';
import 'package:prix_vif/services/scan_repository.dart';

ScannedItem _item(String id, double price, String store, int day, {double? quantity = 1, String? unit = 'L'}) =>
    ScannedItem(
      id: id,
      name: 'Lait',
      brand: 'Lactel',
      price: price,
      quantity: quantity,
      unit: unit,
      scanDate: DateTime(2026, 11, day),
      barcode: 'lait',
      storeName: store,
    );

void main() {
  late ScanRepository repository;
  late ProductAnalysisService service;

  setUp(() async {
    Hive.init(Directory.systemTemp.createTempSync('prix_vif_ticket_lines').path);
    repository = ScanRepository();
    await repository.init();
    service = ProductAnalysisService(repository, lookupBarcode: (_) async => null);
  });

  tearDown(() async => Hive.deleteFromDisk());

  Future<void> save(ScannedItem item, String type) =>
      repository.saveScan(ScanSession(id: 's_${item.id}', date: item.scanDate, type: type, items: [item]));

  test('fiche produit : courbe, dernier prix et prix au litre d\'un article', () async {
    await save(_item('a', 1.05, 'Leclerc', 1), 'barcode');
    await save(_item('b', 2.10, 'Leclerc', 20, quantity: 2, unit: 'x 1 L'), 'ticket');
    await save(_item('c', 1.20, 'Lidl', 20), 'barcode');

    final analysis = service.buildAnalysis('lait', 'Lait');
    final points = analysis.priceHistoryByStore['Leclerc']!.pricePoints;
    expect(points.map((p) => p.price), [1.05, 1.05]);
    expect(points.last.articleCount, 2);
    expect(points.last.paidPrice, 2.10);
    expect(points.map((p) => p.unitPrice!.format()), ['1,05 €/L', '1,05 €/L']);
    expect(analysis.storeComparison.cheapestStore!.storeName, 'Leclerc');
    expect(analysis.storeComparison.storePrices['Leclerc']!.lastPrice, 1.05);

    final data = await service.load('lait', 'Lait');
    expect(data.storePrices!.cheapest.storeName, 'Leclerc');

    // La session garde ce qui a été payé
    final sessions = await repository.getAllScans();
    expect(sessions.firstWhere((s) => s.type == 'ticket').totalAmount, 2.10);
    expect(repository.getScannedItem('b')!.price, 2.10);
  });

  test('ajouter un prix après une ligne « 3 unité » : un seul article', () async {
    await save(_item('a', 6.00, 'Leclerc', 1, quantity: 3, unit: 'unité'), 'ticket');
    final added = await repository.addPriceForProduct('lait', storeName: 'Lidl', price: 2.10);
    expect((added!.quantity, added.unit), (null, null));
    expect(service.buildAnalysis('lait', 'Lait').storeComparison.storePrices['Lidl']!.lastPrice, 2.10);
  });
}
