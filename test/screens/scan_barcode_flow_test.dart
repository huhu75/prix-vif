import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:prix_vif/models.dart';
import 'package:prix_vif/screens/scan_result_screen.dart';
import 'package:prix_vif/screens/scan_screen.dart';
import 'package:prix_vif/services/open_food_facts_service.dart';
import 'package:prix_vif/services/scan_repository.dart';

import '../helpers/app_test_helpers.dart';

// Fichier à part : l'app entière (autres tests du scanner) laisse des boîtes
// Hive à moitié ouvertes dans son processus ; ici, une base réelle par test.

/// Laisse les écritures Hive (vraies E/S) se terminer tout en faisant avancer
/// l'horloge simulée du test
Future<void> _settleIo(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

final _milk = OFFProduct(
  barcode: '123',
  name: 'Lait demi-écrémé',
  brand: 'Lactel',
  categories: const [],
  quantity: 1,
  unit: 'L',
  allergens: const [],
  nutrientLevels: const {},
  nutriments: const {},
);

ScannedItem _item(String id, double price, String store, int day) => ScannedItem(
      id: id,
      name: 'Lait demi-écrémé',
      brand: 'Lactel',
      price: price,
      scanDate: DateTime(2026, 11, day),
      barcode: '123',
      storeName: store,
    );

void main() {
  setUpAll(() async {
    await initializeDateFormatting('fr_FR', null);
  });

  group('Code-barres lu', () {
    late ScanRepository repository;
    late int saves;

    setUp(() async {
      mockPluginChannels();
      useTallTestScreen();
      Hive.init(Directory.systemTemp.createTempSync('prix_vif_scan_result_flow').path);
      repository = ScanRepository();
      await repository.init();
      await repository.saveScan(ScanSession(id: 'a', date: DateTime(2026, 11, 20), storeName: 'Lidl', items: [
        _item('a1', 0.95, 'Lidl', 20),
      ]));
      await repository.saveScan(ScanSession(id: 'b', date: DateTime(2026, 11, 21), storeName: 'Carrefour', items: [
        _item('b1', 1.09, 'Carrefour', 21),
      ]));
      await repository.saveSelectedStore('Carrefour');
      saves = 0;
    });

    tearDown(() async {
      resetTestScreen();
      await Hive.deleteFromDisk();
    });

    testWidgets('Résultat du scan, enregistrement avec le magasin pré-rempli, puis « Annuler le dernier »',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: ScanScreen(
          repository: repository,
          lookupBarcode: (_) async => _milk,
          onScanSaved: () async => saves++,
        ),
      ));
      await _settleIo(tester);
      final scanner = tester.state<ScanScreenState>(find.byType(ScanScreen));

      // Code-barres lu (démarré hors de l'horloge simulée : lectures Hive réelles)
      await tester.runAsync(() async {
        scanner.handleBarcode('123');
      });
      await _settleIo(tester);

      expect(find.byType(ScanResultScreen), findsOneWidget);
      expect(find.text('Déjà vu dans 2 magasins'), findsOneWidget);
      expect(find.text('chez Carrefour'), findsOneWidget, reason: 'dernier magasin utilisé');

      await tester.enterText(find.byKey(const ValueKey('scan_result_price')), '1,05');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('scan_result_save')));
      await _settleIo(tester);

      // Retour au scanner, prêt pour le produit suivant
      expect(find.byType(ScanResultScreen), findsNothing);
      expect(find.text('1 prix enregistré'), findsOneWidget);
      expect(saves, 1);
      final carrefour = repository.getArticlesForProduct('123').where((a) => a.storeName == 'Carrefour');
      expect(carrefour.map((a) => a.price), containsAll([1.09, 1.05]));

      // Démarré hors de l'horloge simulée : la suppression écrit dans Hive
      await tester.runAsync(() => tester.tap(find.byKey(const ValueKey('scan_undo_last'))));
      await _settleIo(tester);
      expect(find.byKey(const ValueKey('scan_session_banner')), findsNothing);
      expect(repository.countProductArticles('123'), 2);
      expect(saves, 2);
      expect(find.textContaining('retiré (1,05 €)'), findsOneWidget);
    });

    testWidgets('produit de Ma liste scanné : coché tout seul, décoché par « Annuler le dernier » (v2.10.0)',
        (tester) async {
      await tester.runAsync(() => repository.addToShoppingList(productId: '123', name: 'Lait demi-écrémé', barcode: '123'));
      await tester.pumpWidget(MaterialApp(
        home: ScanScreen(repository: repository, lookupBarcode: (_) async => _milk),
      ));
      await _settleIo(tester);
      final scanner = tester.state<ScanScreenState>(find.byType(ScanScreen));
      await tester.runAsync(() async {
        scanner.handleBarcode('123');
      });
      await _settleIo(tester);

      await tester.enterText(find.byKey(const ValueKey('scan_result_price')), '1,05');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('scan_result_save')));
      await _settleIo(tester);

      expect(repository.getShoppingList().single.checked, isTrue);
      expect(find.byKey(const ValueKey('scan_checked_in_list')), findsOneWidget, reason: 'dit dans le bandeau');

      await tester.runAsync(() => tester.tap(find.byKey(const ValueKey('scan_undo_last'))));
      await _settleIo(tester);
      expect(repository.getShoppingList().single.checked, isFalse);
    });

    testWidgets('« Scanner le suivant sans enregistrer » ne garde rien', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: ScanScreen(repository: repository, lookupBarcode: (_) async => null),
      ));
      await _settleIo(tester);
      final scanner = tester.state<ScanScreenState>(find.byType(ScanScreen));

      await tester.runAsync(() async {
        scanner.handleBarcode('999');
      });
      await _settleIo(tester);
      expect(find.text('Produit inconnu'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('scan_result_skip')));
      await _settleIo(tester);
      expect(find.byType(ScanResultScreen), findsNothing);
      expect(find.byKey(const ValueKey('scan_session_banner')), findsNothing);
      expect(repository.countProductArticles('999'), 0);
    });

    testWidgets('produit inconnu nommé : reconnu par son nom au scan suivant', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: ScanScreen(repository: repository, lookupBarcode: (_) async => null),
      ));
      await _settleIo(tester);
      final scanner = tester.state<ScanScreenState>(find.byType(ScanScreen));

      await tester.runAsync(() async {
        scanner.handleBarcode('999');
      });
      await _settleIo(tester);
      expect(find.text('PRODUIT INCONNU'), findsWidgets);
      await tester.enterText(find.byKey(const ValueKey('scan_result_name')), 'Sablés de Retz');
      await tester.enterText(find.byKey(const ValueKey('scan_result_amount')), '250');
      await tester.tap(find.byKey(const ValueKey('scan_result_unit_g')));
      await tester.enterText(find.byKey(const ValueKey('scan_result_price')), '2,10');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('scan_result_save')));
      await _settleIo(tester);

      final saved = repository.getArticlesForProduct('999').single;
      expect((saved.name, saved.quantity, saved.unit, saved.storeName), ('Sablés de Retz', 250.0, 'g', 'Carrefour'));

      // Open Food Facts ne le connaît toujours pas : le nom donné suffit
      await tester.runAsync(() async {
        scanner.handleBarcode('999');
      });
      await _settleIo(tester);
      expect(find.text('PRODUIT RECONNU'), findsWidgets);
      expect(find.text('Sablés de Retz'), findsOneWidget);
      expect(find.text('250 g'), findsOneWidget);
      expect(find.text('Toujours 2,10 €'), findsOneWidget);
    });

    testWidgets('« Taper ou chercher » : code tapé, nouveau produit sans code, puis retrouvé par son nom',
        (tester) async {
      final lookedUp = <String>[];
      await tester.pumpWidget(MaterialApp(
        home: ScanScreen(
          repository: repository,
          lookupBarcode: (code) async {
            lookedUp.add(code);
            return null;
          },
        ),
      ));
      await _settleIo(tester);

      Future<void> openLookup(String query) async {
        await tester.runAsync(() => tester.tap(find.byKey(const ValueKey('scan_type_or_search'))));
        await _settleIo(tester);
        expect(find.text('Taper ou chercher'), findsWidgets);
        await tester.enterText(find.byKey(const ValueKey('product_lookup_query')), query);
        await tester.pump();
      }

      // Code-barres abîmé : tapé à la main, comme s'il était scanné
      await openLookup('12345678');
      await tester.runAsync(() => tester.tap(find.byKey(const ValueKey('product_lookup_barcode'))));
      await _settleIo(tester);
      expect(lookedUp, ['12345678']);
      expect(find.text('Code-barres 12345678 : pas trouvé sur Open Food Facts'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('scan_result_skip')));
      await _settleIo(tester);

      // Pas de code-barres : « Créer « Bananes » »
      await openLookup('Bananes');
      expect(find.byKey(const ValueKey('product_lookup_known_0')), findsNothing);
      await tester.runAsync(() => tester.tap(find.byKey(const ValueKey('product_lookup_create'))));
      await _settleIo(tester);
      expect(find.text('NOUVEAU PRODUIT'), findsWidgets);
      await tester.enterText(find.byKey(const ValueKey('scan_result_price')), '1,99');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('scan_result_save')));
      await _settleIo(tester);

      Future<List<ScannedItem>> bananas() async => [
            for (final session in await repository.getAllScans())
              for (final item in session.items)
                if (item.name == 'Bananes') item,
          ];
      final first = (await tester.runAsync(bananas))!;
      expect(first.single.barcode, isNull);
      expect(first.single.price, 1.99);

      // La fois suivante : dans « Tes produits », avec son prix
      await openLookup('banan');
      expect(find.text('Bananes'), findsOneWidget);
      expect(find.text('1,99 € chez Carrefour'), findsOneWidget);
      await tester.runAsync(() => tester.tap(find.byKey(const ValueKey('product_lookup_known_0'))));
      await _settleIo(tester);
      expect(find.text('PRODUIT RECONNU'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('scan_result_same_price')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('scan_result_save')));
      await _settleIo(tester);
      final both = (await tester.runAsync(bananas))!;
      expect(both.map((a) => (a.price, a.storeName)), [(1.99, 'Carrefour'), (1.99, 'Carrefour')]);
      expect(find.text('2 prix enregistrés'), findsOneWidget);
    });

    testWidgets('« Taper ou chercher » : une fiche Open Food Facts trouvée par son nom', (tester) async {
      final searched = <String>[];
      await tester.pumpWidget(MaterialApp(
        home: ScanScreen(
          repository: repository,
          lookupBarcode: (_) async => fail('pas de nouvelle recherche par code'),
          searchProducts: (query) async {
            searched.add(query);
            return [_milk];
          },
        ),
      ));
      await _settleIo(tester);

      await tester.runAsync(() => tester.tap(find.byKey(const ValueKey('scan_type_or_search'))));
      await _settleIo(tester);
      await tester.enterText(find.byKey(const ValueKey('product_lookup_query')), 'lait lactel');
      await tester.pump();
      // Déjà relevé : proposé tout de suite ; Open Food Facts seulement à la demande
      expect(find.byKey(const ValueKey('product_lookup_known_0')), findsOneWidget);
      expect(searched, isEmpty);
      await tester.runAsync(() => tester.tap(find.byKey(const ValueKey('product_lookup_off'))));
      await _settleIo(tester);
      expect(searched, ['lait lactel']);
      await tester.runAsync(() => tester.tap(find.byKey(const ValueKey('product_lookup_off_0'))));
      await _settleIo(tester);

      expect(find.byType(ScanResultScreen), findsOneWidget);
      expect(find.text('Déjà vu dans 2 magasins'), findsOneWidget);
    });
  });
}
