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
      expect(find.textContaining('retiré (1.05 €)'), findsOneWidget);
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
  });
}
