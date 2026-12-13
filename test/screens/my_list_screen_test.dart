import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:prix_vif/models.dart';
import 'package:prix_vif/screens/my_list_screen.dart';
import 'package:prix_vif/services/scan_repository.dart';

import '../helpers/app_test_helpers.dart';

ScannedItem _item(String id, String name, double price, String store, DateTime date) => ScannedItem(
      id: id,
      name: name,
      brand: 'Marque',
      price: price,
      scanDate: date,
      barcode: name.toLowerCase(),
      storeName: store,
    );

List<ScanSession> _sessions() {
  final d1 = DateTime(2026, 11, 1);
  final d2 = DateTime(2026, 11, 10);
  return [
    ScanSession(id: 's1', date: d1, items: [
      _item('1', 'Lait', 1.20, 'Carrefour', d1),
      _item('2', 'Pain', 1.00, 'Carrefour', d1),
      _item('3', 'Lessive', 4.50, 'Carrefour', d1),
    ]),
    ScanSession(id: 's2', date: d2, items: [
      _item('5', 'Lait', 0.99, 'Leclerc', d2),
      _item('6', 'Pain', 1.10, 'Leclerc', d2),
      _item('7', 'Lessive', 3.90, 'Leclerc', d2),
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
  late ScanRepository repository;

  setUpAll(() async {
    await initializeDateFormatting('fr_FR', null);
  });

  setUp(() async {
    Hive.init(Directory.systemTemp.createTempSync('prix_vif_mylist').path);
    repository = ScanRepository();
    await repository.init();
  });

  tearDown(() async {
    await Hive.deleteFromDisk();
  });

  void onProductTap(String id, String name, {int initialTabIndex = 0}) {}

  testWidgets('liste vide : le panier habituel (comme avant v2.5.0)', (tester) async {
    await tester.pumpWidget(MaterialApp(home: MyListScreen(sessions: _sessions(), onProductTap: onProductTap, repository: repository)));
    await _settle(tester);
    expect(find.text('Où faire mes courses ?'), findsOneWidget);
    expect(find.byKey(const ValueKey('shopping_list_view')), findsNothing);
  });

  testWidgets('liste remplie : synthèse + articles, quantité modifiable, suppression', (tester) async {
    await tester.runAsync(() async {
      await repository.addToShoppingList(productId: 'lait', name: 'Lait', barcode: 'lait', quantity: 2);
      await repository.addToShoppingList(productId: 'lessive', name: 'Lessive', barcode: 'lessive', quantity: 1);
    });

    await tester.pumpWidget(MaterialApp(home: MyListScreen(sessions: _sessions(), onProductTap: onProductTap, repository: repository)));
    await _settle(tester);

    // Synthèse : meilleur magasin unique + barres + conclusion (2 comparés < 3 donc pas concluant ici)
    expect(find.byKey(const ValueKey('list_synthesis_section')), findsOneWidget);
    expect(find.textContaining('Ta liste, où la faire le moins cher ?'), findsOneWidget);
    expect(find.byKey(const ValueKey('list_not_conclusive')), findsOneWidget);
    // Liste
    expect(find.text('Ma liste (2)'), findsOneWidget);
    expect(find.byKey(const ValueKey('list_item_bc_lait')), findsOneWidget);
    expect(find.byKey(const ValueKey('list_qty_bc_lait')), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.textContaining('moins cher : 0,99 € chez Leclerc'), findsOneWidget);

    // Quantité + : 2 → 3 dans le dépôt
    await tester.runAsync(() => tester.tap(find.byKey(const ValueKey('list_qty_plus_bc_lait'))));
    await _settle(tester);
    expect(repository.shoppingListQuantity('bc_lait'), 3);

    // Suppression de la lessive (à 1, « − » devient la corbeille)
    await tester.ensureVisible(find.byKey(const ValueKey('list_remove_bc_lessive')));
    await tester.pump();
    await tester.runAsync(() => tester.tap(find.byKey(const ValueKey('list_remove_bc_lessive'))));
    await _settle(tester);
    expect(repository.getShoppingList().map((i) => i.productKey), ['bc_lait']);
    expect(find.text('Ma liste (1)'), findsOneWidget);
  });

  testWidgets('liste remplie avec 3 produits comparés : conclusion + panier panaché', (tester) async {
    await tester.runAsync(() async {
      await repository.addToShoppingList(productId: 'lait', name: 'Lait', barcode: 'lait');
      await repository.addToShoppingList(productId: 'pain', name: 'Pain', barcode: 'pain');
      await repository.addToShoppingList(productId: 'lessive', name: 'Lessive', barcode: 'lessive');
    });

    await tester.pumpWidget(MaterialApp(home: MyListScreen(sessions: _sessions(), onProductTap: onProductTap, repository: repository)));
    await _settle(tester);

    // Leclerc couvre 3 produits, total 5.99 ; panaché 5.89 → économie 0,10 €
    expect(find.byKey(const ValueKey('list_single_total')), findsOneWidget);
    expect(find.textContaining('Tout acheter chez Leclerc : 5,99 €'), findsOneWidget);
    expect(find.byKey(const ValueKey('list_optimal_total')), findsOneWidget);
    expect(find.textContaining('tu économises 0,10 €'), findsOneWidget);
  });

  group('en magasin (v2.10.0)', () {
    setUp(useTallTestScreen);
    tearDown(resetTestScreen);

    Future<void> fillList(WidgetTester tester) async {
      await tester.runAsync(() async {
        await repository.addToShoppingList(productId: 'lait', name: 'Lait', barcode: 'lait');
        await repository.addToShoppingList(productId: 'pain', name: 'Pain', barcode: 'pain');
        await repository.addToShoppingList(productId: 'lessive', name: 'Lessive', barcode: 'lessive');
      });
      await tester.pumpWidget(MaterialApp(home: MyListScreen(sessions: _sessions(), onProductTap: onProductTap, repository: repository)));
      await _settle(tester);
    }

    Future<void> tapAndSettle(WidgetTester tester, String key) async {
      await tester.ensureVisible(find.byKey(ValueKey(key)));
      await tester.pump();
      await tester.runAsync(() => tester.tap(find.byKey(ValueKey(key))));
      await _settle(tester);
    }

    testWidgets('vider la liste, retirer un produit : tout de suite, avec « Annuler » (v2.12.0)', (tester) async {
      await tester.runAsync(() async {
        await repository.addToShoppingList(productId: 'lait', name: 'Lait', barcode: 'lait');
        await repository.addToShoppingList(productId: 'pain', name: 'Pain', barcode: 'pain');
        await repository.addToShoppingList(productId: 'lessive', name: 'Lessive', barcode: 'lessive');
      });
      // Comme dans l'app : l'écran est reconstruit après chaque changement de la liste
      await tester.pumpWidget(MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) => MyListScreen(
            sessions: _sessions(),
            onProductTap: onProductTap,
            repository: repository,
            onListChanged: () async => setState(() {}),
          ),
        ),
      ));
      await _settle(tester);

      // Une ligne : la corbeille, puis « Annuler »
      await tapAndSettle(tester, 'list_remove_bc_lessive');
      expect(repository.getShoppingList().length, 2);
      expect(find.text('« Lessive » retiré de ta liste'), findsOneWidget);
      await tester.runAsync(() => tester.tap(find.byKey(const ValueKey('undo_action'))));
      await _settle(tester);
      expect(repository.getShoppingList().length, 3);
      expect(find.text('Ma liste (3)'), findsOneWidget);

      // Vider : sans question, la liste disparaît, « Annuler » la remet
      await tester.scrollUntilVisible(find.byKey(const ValueKey('clear_list')), -200);
      await tapAndSettle(tester, 'clear_list');
      expect(repository.getShoppingList(), isEmpty);
      expect(find.byKey(const ValueKey('shopping_list_view')), findsNothing, reason: 'liste vide : le panier habituel');
      expect(find.text('Liste vidée'), findsOneWidget);
      await tester.runAsync(() => tester.tap(find.byKey(const ValueKey('undo_action'))));
      await _settle(tester);
      expect(repository.getShoppingList().length, 3);
      expect(find.text('Ma liste (3)'), findsOneWidget);
    });

    testWidgets('case cochée : dans le caddie, puis « Retirer les cochés »', (tester) async {
      await fillList(tester);
      expect(find.byKey(const ValueKey('remove_checked')), findsNothing);

      await tapAndSettle(tester, 'list_check_bc_lait');
      expect(repository.getShoppingList().firstWhere((i) => i.productKey == 'bc_lait').checked, isTrue);
      expect(find.text('Dans le caddie (1)'), findsOneWidget);
      expect(find.text('Retirer les cochés (1)'), findsOneWidget);
      expect(find.byKey(const ValueKey('list_qty_bc_lait')), findsNothing, reason: 'pas de quantité sur un produit pris');
      // Le produit coché passe après les autres
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('list_item_bc_lait'))).dy,
        greaterThan(tester.getTopLeft(find.byKey(const ValueKey('list_item_bc_lessive'))).dy),
      );

      await tapAndSettle(tester, 'remove_checked');
      expect(repository.getShoppingList().map((i) => i.productKey), ['bc_pain', 'bc_lessive']);
      expect(find.text('1 produit retiré de ta liste'), findsOneWidget);
      expect(find.byKey(const ValueKey('remove_checked')), findsNothing);
    });

    testWidgets('« Par magasin » puis « Je suis chez Carrefour »', (tester) async {
      await fillList(tester);

      // Par magasin : chaque produit là où il est le moins cher
      await tapAndSettle(tester, 'list_by_store');
      expect(repository.shoppingListByStore, isTrue);
      expect(find.text('À prendre chez Leclerc (2)'), findsOneWidget);
      expect(find.text('À prendre chez Carrefour (1)'), findsOneWidget);

      // « Je suis chez… » : la feuille des magasins (ouverte hors de l'horloge
      // simulée : le choix écrit dans Hive)
      await tester.runAsync(() => tester.tap(find.byKey(const ValueKey('list_here'))));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Tu es dans quel magasin ?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('store_pick_Carrefour')));
      await _settle(tester);

      expect(repository.getShoppingHere(), 'Carrefour');
      expect(repository.getSelectedStore(), 'Carrefour', reason: 'pré-rempli au scan');
      expect(find.text('Je suis chez Carrefour'), findsOneWidget);
      expect(find.text('À prendre ici, chez Carrefour (1)'), findsOneWidget);
      String subtitle(String key) => tester.widget<Text>(find.byKey(ValueKey('list_subtitle_$key'))).data!;
      expect(subtitle('bc_pain'), '1,00 € ici · le moins cher');
      expect(subtitle('bc_lait'), '1,20 € ici · 0,21 € de moins chez Leclerc');

      // Retour à la liste simple : triée pour Carrefour
      await tapAndSettle(tester, 'list_by_store');
      expect(find.text('Triée pour Carrefour : le moins cher ici d\'abord'), findsOneWidget);
      expect(
        tester.getTopLeft(find.byKey(const ValueKey('list_item_bc_pain'))).dy,
        lessThan(tester.getTopLeft(find.byKey(const ValueKey('list_item_bc_lait'))).dy),
      );

      // Plus en magasin : la liste reprend son ordre
      await tapAndSettle(tester, 'list_here_clear');
      expect(repository.getShoppingHere(), isNull);
      expect(find.text('Je suis chez…'), findsOneWidget);
      expect(find.textContaining('Triée pour'), findsNothing);
    });
  });
}
