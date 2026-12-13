// Le ticket qui apprend (v2.11.0) : mémoire des lignes de ticket validées
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:prix_vif/analytics/analytics.dart';
import 'package:prix_vif/models.dart';
import 'package:prix_vif/models/extracted_ticket_item.dart';
import 'package:prix_vif/models/hive_models.dart';
import 'package:prix_vif/services/open_food_facts_service.dart';
import 'package:prix_vif/services/scan_repository.dart';
import 'package:prix_vif/services/ticket_matcher.dart';

OFFProduct _off(String barcode, String name, {double? quantity, String? unit, String brand = 'Lactel'}) => OFFProduct(
      barcode: barcode,
      name: name,
      brand: brand,
      categories: const [],
      quantity: quantity,
      unit: unit,
      allergens: const [],
      nutrientLevels: const {},
      nutriments: const {},
    );

ScanSession _session(String id, ScannedItem item, {String type = 'barcode'}) =>
    ScanSession(id: id, date: item.scanDate, storeName: item.storeName, type: type, items: [item]);

void main() {
  late ScanRepository repository;

  setUp(() async {
    Hive.init(Directory.systemTemp.createTempSync('prix_vif_ticket_memory').path);
    repository = ScanRepository();
    await repository.init();
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
  });

  test('libellés retenus sans tenir compte des accents, majuscules ni ponctuation', () async {
    await repository.rememberTicketLabel(StoredTicketLabel(
      label: 'LAIT DEMI-ÉCR. 1L',
      barcode: '123',
      name: 'Lait demi-écrémé',
      quantity: 1,
      unit: 'L',
      learnedAt: DateTime(2026, 12, 1),
    ));
    final found = repository.getTicketLabel('lait demi ecr 1l');
    expect((found?.barcode, found?.quantity, found?.unit), ('123', 1.0, 'L'));
    expect(repository.ticketLabelCount, 1);

    await repository.forgetTicketLabel('Lait Demi Écr 1L');
    expect(repository.getTicketLabel('LAIT DEMI-ÉCR. 1L'), isNull);
  });

  group('TicketMatcher', () {
    test('ligne déjà validée : retrouvée sans chercher sur Open Food Facts', () async {
      await repository.rememberTicketLabel(StoredTicketLabel(
        label: 'LAIT DEMI ECR',
        barcode: '123',
        name: 'Lait demi-écrémé',
        brand: 'Lactel',
        quantity: 1,
        unit: 'L',
        learnedAt: DateTime(2026, 12, 1),
      ));
      var searches = 0;
      final matcher = TicketMatcher(repository: repository, searchByName: (_) async {
        searches++;
        return [_off('999', 'Autre lait')];
      });

      final line = await matcher.matchLine(rawName: 'LAIT DEMI ECR', price: 1.05, quantity: 2);
      expect(searches, 0);
      expect(line.learned, isTrue);
      expect(line.matchedProduct!.barcode, '123');
      expect(line.matchedProduct!.source, ticketMemorySource);
      expect((line.contentsQuantity, line.contentsUnit), (1.0, 'L'));
    });

    test('ligne nouvelle : Open Food Facts, contenance du foyer avant celle de la fiche', () async {
      final scanned = ScannedItem(
        id: 'a1',
        name: 'Lait demi-écrémé',
        brand: 'Lactel',
        price: 1.10,
        quantity: 50,
        unit: 'cl',
        scanDate: DateTime(2026, 11, 20),
        barcode: '123',
        storeName: 'Lidl',
      );
      final matcher = TicketMatcher(
        repository: repository,
        sessions: [_session('s1', scanned)],
        searchByName: (_) async => [_off('123', 'Lait demi-écrémé', quantity: 1, unit: 'L')],
      );

      final line = await matcher.matchLine(rawName: 'LAIT DEMI ECR', price: 1.05, quantity: 1);
      expect(line.learned, isFalse);
      expect((line.contentsQuantity, line.contentsUnit), (50.0, 'cl'), reason: 'contenance relevée par le foyer');

      final other = await TicketMatcher(
        repository: repository,
        searchByName: (_) async => [_off('456', 'Beurre', quantity: 250, unit: 'g')],
      ).matchLine(rawName: 'BEURRE DOUX', price: 2.0, quantity: 1);
      expect((other.contentsQuantity, other.contentsUnit), (250.0, 'g'), reason: 'contenance de la fiche');
    });

    test('recherche indisponible : la ligne reste sans fiche', () async {
      final matcher = TicketMatcher(repository: repository, searchByName: (_) async => throw Exception('503'));
      final line = await matcher.matchLine(rawName: 'BAGUETTE', price: 1.1, quantity: 1);
      expect(line.matchedProduct, isNull);
      expect(line.hasContents, isFalse);
    });

    test('à l\'import : retient le produit et la contenance, oublie une ligne sans fiche, ignore les décochées',
        () async {
      await repository.rememberTicketLabel(StoredTicketLabel(
        label: 'PAIN MIE',
        name: 'Pain de mie',
        learnedAt: DateTime(2026, 12, 1),
      ));
      final matcher = TicketMatcher(repository: repository, searchByName: (_) async => []);
      final lait = ExtractedTicketItem(
        rawName: 'LAIT DEMI ECR',
        price: 1.05,
        quantity: 1,
        matchedProduct: _off('123', 'Lait demi-écrémé'),
        candidates: const [],
        contentsQuantity: 1,
        contentsUnit: 'L',
      );
      final baguette = ExtractedTicketItem(
        rawName: 'BAGUETTE TRADI',
        price: 1.2,
        quantity: 1,
        candidates: const [],
        contentsQuantity: 250,
        contentsUnit: 'g',
      );
      final painRefused = ExtractedTicketItem(rawName: 'PAIN MIE', price: 1.5, quantity: 1, candidates: const []);
      final unchecked = ExtractedTicketItem(
        rawName: 'CHIPS',
        price: 2,
        quantity: 1,
        matchedProduct: _off('777', 'Chips'),
        candidates: const [],
        isSelected: false,
      );

      expect(await matcher.learn([lait, baguette, painRefused, unchecked]), 2);
      final laitLabel = repository.getTicketLabel('LAIT DEMI ECR')!;
      expect((laitLabel.barcode, laitLabel.brand, laitLabel.quantity, laitLabel.unit), ('123', 'Lactel', 1.0, 'L'));
      // Sans fiche mais avec sa contenance : retenu sous son nom de ticket, marque telle que l'import l'écrit
      final baguetteLabel = repository.getTicketLabel('BAGUETTE TRADI')!;
      expect((baguetteLabel.name, baguetteLabel.brand, baguetteLabel.quantity), ('BAGUETTE TRADI', unknownBrand, 250.0));
      expect(repository.getTicketLabel('PAIN MIE'), isNull, reason: 'importé sans fiche : association oubliée');
      expect(repository.getTicketLabel('CHIPS'), isNull, reason: 'décoché : rien appris');
    });

    test('un produit retenu sans code-barres garde la même clé produit au ticket suivant', () async {
      final matcher = TicketMatcher(repository: repository, searchByName: (_) async => []);
      await matcher.learn([
        ExtractedTicketItem(
          rawName: 'BAGUETTE TRADI',
          price: 1.2,
          quantity: 1,
          candidates: const [],
          contentsQuantity: 250,
          contentsUnit: 'g',
        ),
      ]);
      final again = await matcher.matchLine(rawName: 'BAGUETTE TRADI', price: 1.25, quantity: 1);
      final product = again.matchedProduct!;
      // L'import écrit le nom et la marque du produit : même clé que la première fois (sans fiche)
      expect(
        productKeyFor(barcode: product.barcode, name: product.name, brand: product.brand),
        productKeyFor(name: 'BAGUETTE TRADI', brand: unknownBrand),
      );
    });
  });

  test('« Pas le bon produit » corrige aussi la ligne de ticket retenue', () async {
    await repository.rememberTicketLabel(StoredTicketLabel(
      label: 'LAIT DEMI ECR',
      barcode: '123',
      name: 'Lait entier',
      quantity: 1,
      unit: 'L',
      learnedAt: DateTime(2026, 12, 1),
    ));
    await repository.rememberTicketLabel(StoredTicketLabel(
      label: 'BEURRE DOUX',
      barcode: '456',
      name: 'Beurre',
      learnedAt: DateTime(2026, 12, 1),
    ));

    await repository.rematchProduct('123', name: 'Lait demi-écrémé', brand: 'Lactel', barcode: '789', packQuantity: 50, packUnit: 'cl');

    final lait = repository.getTicketLabel('LAIT DEMI ECR')!;
    expect((lait.barcode, lait.name, lait.brand, lait.quantity, lait.unit), ('789', 'Lait demi-écrémé', 'Lactel', 50.0, 'cl'));
    expect(repository.getTicketLabel('BEURRE DOUX')!.barcode, '456', reason: 'autre produit : inchangé');
  });

  test('productContents : la contenance telle qu\'écrite, hors lots et lignes comptées', () {
    ScannedItem item(String id, double? quantity, String? unit, int day) => ScannedItem(
          id: id,
          name: 'Lait',
          brand: 'Lactel',
          price: 1,
          quantity: quantity,
          unit: unit,
          scanDate: DateTime(2026, 11, day),
          barcode: '123',
          storeName: 'Lidl',
        );
    final sessions = [
      _session('a', item('a', 1, 'L', 1)),
      _session('b', item('b', 2, 'x 1 L', 5), type: 'ticket'),
      _session('c', item('c', 3, 'unité', 6), type: 'ticket'),
    ];
    final observations = ProductObservation.fromSessions(sessions);
    expect(productContents(observations), (quantity: 1.0, unit: 'L'));
  });
}
