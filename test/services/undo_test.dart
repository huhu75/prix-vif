// Confiance (v2.12.0) : suppressions annulables et exemples séparés des vrais prix
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:prix_vif/models.dart';
import 'package:prix_vif/services/scan_repository.dart';

ScannedItem _item(String id, String name, double price, {String store = 'Lidl', String? barcode}) => ScannedItem(
      id: id,
      name: name,
      brand: 'Marque',
      price: price,
      scanDate: DateTime(2026, 11, 20),
      barcode: barcode ?? 'ean_$name',
      storeName: store,
    );

ScanSession _session(String id, List<ScannedItem> items) =>
    ScanSession(id: id, items: items, date: DateTime(2026, 11, 20), storeName: items.first.storeName);

void main() {
  late ScanRepository repository;

  setUp(() async {
    Hive.init(Directory.systemTemp.createTempSync('prix_vif_undo').path);
    repository = ScanRepository();
    await repository.init();
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
  });

  group('Annuler une suppression', () {
    test('un produit supprimé revient avec ses prix et sa session', () async {
      await repository.saveScan(_session('s1', [_item('a1', 'Lait', 1.05), _item('a2', 'Beurre', 2.10)]));
      await repository.saveScan(_session('s2', [_item('a3', 'Lait', 1.10, store: 'Leclerc')]));

      final change = await repository.undoable(() => repository.deleteProduct('ean_Lait'));
      expect(change.isEmpty, isFalse);
      expect(repository.countProductArticles('ean_Lait'), 0);
      expect((await repository.getAllScans()).map((s) => s.id), ['s1'], reason: 'session vide supprimée');

      await repository.undo(change);
      expect(repository.countProductArticles('ean_Lait'), 2);
      final sessions = await repository.getAllScans();
      expect(sessions.map((s) => s.id).toSet(), {'s1', 's2'});
      expect(sessions.firstWhere((s) => s.id == 's1').items.map((i) => i.id).toSet(), {'a1', 'a2'});
    });

    test('ce qui a changé ailleurs après la suppression est gardé', () async {
      await repository.saveScan(_session('s1', [_item('a1', 'Lait', 1.05)]));
      await repository.saveScan(_session('s2', [_item('a2', 'Beurre', 2.10)]));

      final change = await repository.undoable(() => repository.deleteScan('s1'));
      // Pendant les quelques secondes : un nouveau prix et une correction ailleurs
      await repository.saveScan(_session('s3', [_item('a3', 'Pain', 1.20)]));
      await repository.updateArticle(_item('a2', 'Beurre', 2.30));

      await repository.undo(change);
      final ids = (await repository.getAllScans()).map((s) => s.id).toSet();
      expect(ids, {'s1', 's2', 's3'});
      expect(repository.getScannedItem('a2')!.price, 2.30);
    });

    test('« Tout supprimer », vider la liste et retirer un magasin s\'annulent aussi', () async {
      await repository.saveScan(_session('s1', [_item('a1', 'Lait', 1.05)]));
      await repository.addToShoppingList(productId: '1', name: 'Lait');
      await repository.addToShoppingList(productId: '2', name: 'Pain');
      await repository.addCustomStore('Biocoop');

      final all = await repository.undoable(repository.clearAllScans);
      final list = await repository.undoable(repository.clearShoppingList);
      final store = await repository.undoable(() => repository.removeStore('Biocoop'));
      expect(await repository.getAllScans(), isEmpty);
      expect(repository.getShoppingList(), isEmpty);
      expect(repository.getAllKnownStores(), isNot(contains('Biocoop')));

      await repository.undo(store);
      await repository.undo(list);
      await repository.undo(all);
      expect((await repository.getAllScans()).single.items.single.id, 'a1');
      expect(repository.getShoppingList().map((i) => i.name).toSet(), {'Lait', 'Pain'});
      expect(repository.getAllKnownStores(), contains('Biocoop'));
    });

    test('une suppression qui ne change rien n\'a rien à annuler', () async {
      final change = await repository.undoable(() => repository.deleteScan('absente'));
      expect(change.isEmpty, isTrue);
    });
  });

  group('Exemples séparés des vrais prix', () {
    test('exemples seuls, puis mêlés à un vrai prix', () {
      final demo = ScanSession.demoSessions;
      final real = _session('ticket_1', [_item('a1', 'Lait', 1.05)]);
      expect(demo.every((s) => s.isDemo), isTrue);
      expect(real.isDemo, isFalse);

      expect(ScanSession.onlyDemo(demo), isTrue);
      expect(ScanSession.onlyDemo([...demo, real]), isFalse);
      expect(ScanSession.onlyDemo(const []), isFalse);
      expect(ScanSession.demoMixedWithReal(demo), isFalse);
      expect(ScanSession.demoMixedWithReal([real]), isFalse);
      expect(ScanSession.demoMixedWithReal([...demo, real]), isTrue);
    });

    test('retirer les exemples s\'annule, et « gardés » est retenu', () async {
      for (final session in ScanSession.demoSessions) {
        await repository.saveScan(session);
      }
      await repository.saveScan(_session('ticket_1', [_item('a1', 'Lait', 1.05)]));

      final change = await repository.undoable(() async {
        await repository.removeDemoData();
      });
      expect(repository.hasDemoData, isFalse);
      expect((await repository.getAllScans()).map((s) => s.id), ['ticket_1']);

      await repository.undo(change);
      expect(repository.hasDemoData, isTrue);
      expect(repository.isDemoKept, isFalse);
      await repository.keepDemoData();
      expect(repository.isDemoKept, isTrue);
    });
  });
}
