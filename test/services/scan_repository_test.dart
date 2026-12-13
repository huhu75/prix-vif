import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:prix_vif/models.dart';
import 'package:prix_vif/services/scan_repository.dart';
import 'package:prix_vif/utils/dates.dart';

ScannedItem _item(String id, {String name = 'Lait', String? store = 'Carrefour', double price = 1.5}) {
  return ScannedItem(
    id: id,
    name: name,
    brand: 'Candia',
    price: price,
    scanDate: DateTime(2026, 11, 17),
    barcode: 'ean_$name',
    storeName: store,
  );
}

ScanSession _session(String id, List<ScannedItem> items, {String type = 'barcode'}) {
  return ScanSession(
    id: id,
    items: items,
    date: DateTime(2026, 11, 17),
    storeName: items.first.storeName,
    type: type,
  );
}

void main() {
  late ScanRepository repository;

  setUp(() async {
    Hive.init(Directory.systemTemp.createTempSync('prix_vif_test').path);
    repository = ScanRepository();
    await repository.init();
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
  });

  group('saveScan', () {
    test('regrouper des scans déjà sauvegardés ne laisse pas de sessions vides', () async {
      // Sauvegarde automatique : une session par article scanné
      final a = _item('a');
      final b = _item('b', name: 'Pain');
      await repository.saveScan(_session('auto_a', [a]));
      await repository.saveScan(_session('auto_b', [b]));

      // Bouton « Enregistrer » : une session regroupant les mêmes articles
      await repository.saveScan(_session('manual', [a, b]));

      final sessions = await repository.getAllScans();
      expect(sessions.map((s) => s.id), ['manual']);
      expect(sessions.single.items.length, 2);
    });

    test('une session dont il reste des articles est conservée', () async {
      final a = _item('a');
      final b = _item('b', name: 'Pain');
      await repository.saveScan(_session('ticket', [a, b], type: 'ticket'));

      await repository.saveScan(_session('manual', [a]));

      final sessions = await repository.getAllScans();
      expect(sessions.map((s) => s.id).toSet(), {'ticket', 'manual'});
    });

    test('init supprime les sessions vides laissées par les anciennes versions', () async {
      await repository.saveScan(_session('pleine', [_item('a')]));
      await Hive.box<Map>('scans').put('vide', {
        'id': 'vide',
        'date': DateTime(2026, 11, 1).toIso8601String(),
        'endDate': null,
        'type': 'barcode',
        'storeName': 'Leclerc',
        'totalAmount': 2.0,
      });

      final reopened = ScanRepository();
      await reopened.init();

      final sessions = await reopened.getAllScans();
      expect(sessions.map((s) => s.id), ['pleine']);
    });
  });

  group('données de démo', () {
    test('le drapeau de démo survit à « Tout supprimer »', () async {
      expect(repository.isDemoSeeded, isFalse);

      await repository.markDemoSeeded();
      await repository.clearAllScans();

      expect(repository.isDemoSeeded, isTrue);
      expect(await repository.getAllScans(), isEmpty);
    });
  });

  group('corrections des articles', () {
    test('updateArticle modifie l\'article sans changer de session', () async {
      final a = _item('a', price: 1.5);
      await repository.saveScan(_session('s1', [a, _item('b', name: 'Pain')]));

      await repository.updateArticle(ScannedItem(
        id: 'a',
        name: 'Lait entier',
        brand: 'Candia',
        price: 1.79,
        quantity: 1,
        unit: 'L',
        scanDate: a.scanDate,
        barcode: a.barcode,
        storeName: 'Leclerc',
      ));

      final session = (await repository.getAllScans()).single;
      final updated = session.items.firstWhere((i) => i.id == 'a');
      expect(session.id, 's1');
      expect(updated.price, 1.79);
      expect(updated.name, 'Lait entier');
      expect(updated.storeName, 'Leclerc');
      expect(updated.unitPrice!.format(), '1,79 €/L');
    });

    test('deleteArticle supprime la session devenue vide', () async {
      await repository.saveScan(_session('s1', [_item('a'), _item('b', name: 'Pain')]));
      await repository.saveScan(_session('s2', [_item('c', name: 'Eau')]));

      await repository.deleteArticle('a');
      await repository.deleteArticle('c');

      final sessions = await repository.getAllScans();
      expect(sessions.map((s) => s.id), ['s1']);
      expect(sessions.single.items.map((i) => i.id), ['b']);
    });
  });

  group('magasins', () {
    test('les magasins ajoutés et le magasin choisi sont conservés', () async {
      await repository.ready;
      await repository.addCustomStore('Intermarché');
      await repository.addCustomStore('intermarché');
      await repository.addCustomStore('Lidl');
      await repository.saveSelectedStore('Lidl');

      final reopened = ScanRepository();
      await reopened.init();
      expect(reopened.getCustomStores(), ['Intermarché', 'Lidl']);
      expect(reopened.getSelectedStore(), 'Lidl');
    });

    test('removeStore masque le magasin, oublie le choix et exclut des magasins connus', () async {
      await repository.ready;
      await repository.addCustomStore('Bio & Co');
      await repository.saveSelectedStore('Bio & Co');
      await repository.saveScan(_session('s1', [_item('a', store: 'Bio & Co')]));

      await repository.removeStore('Bio & Co');
      await repository.removeStore('Carrefour'); // magasin par défaut aussi masquable

      expect(repository.getCustomStores(), isEmpty);
      expect(repository.getHiddenStores(), containsAll(['Bio & Co', 'Carrefour']));
      expect(repository.getSelectedStore(), isNull);
      expect(repository.getAllKnownStores(), isNot(contains('Bio & Co')));
      expect(repository.getAllKnownStores(), isNot(contains('Carrefour')));
      // L'historique des prix n'est pas touché
      expect(repository.getAllStoredArticles().single.storeName, 'Bio & Co');

      final reopened = ScanRepository();
      await reopened.init();
      expect(reopened.getHiddenStores(), containsAll(['Bio & Co', 'Carrefour']));
      expect(reopened.getAllKnownStores(), isNot(contains('Carrefour')));
    });

    test('ré-ajouter un magasin supprimé le rend à nouveau visible', () async {
      await repository.ready;
      await repository.addCustomStore('Lidl');
      await repository.removeStore('Lidl');
      expect(repository.getAllKnownStores(), isNot(contains('Lidl')));

      await repository.addCustomStore('lidl');

      expect(repository.getCustomStores(), ['lidl']);
      expect(repository.getHiddenStores(), isEmpty);
      expect(repository.getAllKnownStores(), contains('lidl'));
    });
  });

  group('retrait des données de démo', () {
    test('seules les sessions de démo sont supprimées', () async {
      for (final session in ScanSession.demoSessions) {
        await repository.saveScan(session);
      }
      await repository.saveScan(_session('mon_scan', [_item('perso')]));
      expect(repository.hasDemoData, isTrue);

      final removed = await repository.removeDemoData();

      expect(removed, ScanSession.demoSessionIds.length);
      expect(repository.hasDemoData, isFalse);
      final sessions = await repository.getAllScans();
      expect(sessions.map((s) => s.id), ['mon_scan']);
    });
  });

  group('contenance d\'un produit (v2.8.0)', () {
    test('donnée à tous ses relevés, en gardant le nombre d\'articles d\'un ticket', () async {
      final scanned = _item('scan', name: 'Pâtes');
      final ticket = ScannedItem(
        id: 'ticket',
        name: 'Pâtes',
        brand: 'Candia',
        price: 2.40,
        quantity: 2,
        unit: 'unité',
        scanDate: DateTime(2026, 11, 18),
        barcode: 'ean_Pâtes',
        storeName: 'Lidl',
      );
      await repository.saveScan(_session('s1', [scanned]));
      await repository.saveScan(_session('s2', [ticket], type: 'ticket'));
      await repository.saveScan(_session('s3', [_item('autre', name: 'Lait')]));

      final updated = await repository.setProductContents('ean_Pâtes', 500, 'g');

      expect(updated, 2);
      final items = {for (final s in await repository.getAllScans()) for (final i in s.items) i.id: i};
      expect((items['scan']!.quantity, items['scan']!.unit), (500.0, 'g'));
      expect((items['ticket']!.quantity, items['ticket']!.unit), (2.0, 'x 500 g'));
      expect(items['autre']!.unit, isNull);
    });
  });

  group('Ma liste en magasin (v2.10.0)', () {
    test('cocher, coche au scan, retirer les cochés, ajout à nouveau décoché', () async {
      await repository.addToShoppingList(productId: 'lait', name: 'Lait', barcode: 'lait');
      await repository.addToShoppingList(productId: 'pain', name: 'Pain', barcode: 'pain');

      await repository.setShoppingListChecked('bc_lait', true);
      expect(repository.getShoppingList().firstWhere((i) => i.productKey == 'bc_lait').checked, isTrue);

      // Coche au scan : seulement un produit de la liste, pas encore coché
      expect(await repository.checkScannedProduct('bc_pain'), isTrue);
      expect(await repository.checkScannedProduct('bc_pain'), isFalse);
      expect(await repository.checkScannedProduct('bc_inconnu'), isFalse);

      // Ajouté à nouveau : de nouveau à prendre
      await repository.addToShoppingList(productId: 'pain', name: 'Pain', barcode: 'pain', quantity: 2);
      expect(repository.getShoppingList().firstWhere((i) => i.productKey == 'bc_pain').checked, isFalse);

      expect(await repository.removeCheckedFromShoppingList(), 1);
      expect(repository.getShoppingList().map((i) => i.productKey), ['bc_pain']);
    });

    test('« Je suis chez X » vaut pour la journée, « Par magasin » est gardé', () async {
      expect(repository.getShoppingHere(), isNull);
      await repository.setShoppingHere('Carrefour');
      expect(repository.getShoppingHere(), 'Carrefour');

      final today = appNow;
      appNow = () => DateTime(2026, 12, 2, 9);
      addTearDown(() => appNow = today);
      expect(repository.getShoppingHere(), isNull, reason: 'le lendemain, la liste reprend son ordre');

      await repository.setShoppingHere('Leclerc');
      await repository.setShoppingHere(null);
      expect(repository.getShoppingHere(), isNull);

      expect(repository.shoppingListByStore, isFalse);
      await repository.setShoppingListByStore(true);
      expect(repository.shoppingListByStore, isTrue);
    });
  });
}
