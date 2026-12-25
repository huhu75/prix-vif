import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prix_vif/analytics/analytics.dart';
import 'package:prix_vif/models.dart';
import 'package:prix_vif/services/open_food_facts_service.dart';
import 'package:prix_vif/widgets/scan/scan_mode_selector.dart';
import 'package:prix_vif/widgets/scan/store_picker_sheet.dart';
import 'package:prix_vif/services/ticket_matcher.dart';
import 'package:prix_vif/widgets/scan/ticket_confirmation_sheet.dart';

import '../helpers/app_test_helpers.dart';

/// Les boutons animés (MagicButton) tournent en boucle : pas de pumpAndSettle possible
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

/// Ouvre une feuille via [open] depuis un bouton et renvoie une fonction lisant son résultat
Future<T? Function()> _openFrom<T>(WidgetTester tester, Future<T?> Function(BuildContext) open) async {
  T? result;
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: Builder(
        builder: (context) => ElevatedButton(
          onPressed: () async => result = await open(context),
          child: const Text('ouvrir'),
        ),
      ),
    ),
  ));
  await tester.tap(find.text('ouvrir'));
  await _settle(tester);
  return () => result;
}

final _evian = OFFProduct(
  barcode: '3068320',
  name: 'Evian',
  brand: 'Evian',
  categories: const ['Waters'],
  quantity: 1.5,
  unit: 'L',
  allergens: const [],
  nutrientLevels: const {},
  nutriments: const {},
);

List<ExtractedTicketItem> _ticketItems() => [
      ExtractedTicketItem(rawName: 'EVIAN 1.5L', price: 5.34, quantity: 6, matchedProduct: _evian, candidates: [_evian]),
      ExtractedTicketItem(rawName: 'BAGUETTE', price: 1.10, quantity: 1, candidates: const []),
      ExtractedTicketItem(rawName: 'BAGUETTE', price: 1.10, quantity: 1, candidates: const []),
    ];

void main() {
  testWidgets('confirmation du ticket : lignes identiques distinctes, packs et magasin pré-rempli', (tester) async {
    final result = await _openFrom<List<ScannedItem>>(
      tester,
      (context) => showModalBottomSheet<List<ScannedItem>>(
        context: context,
        isScrollControlled: true,
        builder: (_) => TicketConfirmationSheet(
          items: _ticketItems(),
          initialStore: 'Leclerc',
          offService: OpenFoodFactsService(),
        ),
      ),
    );

    expect(find.text('Ticket de Leclerc'), findsOneWidget);
    // Le prix lu est celui de la ligne : 6 bouteilles pour 5,34 €, pas 6 × 5,34 €
    expect(find.text('5,34 €'), findsOneWidget);
    expect(find.text('6 x 0,89 €'), findsOneWidget);
    expect(find.text('IMPORTER 3 ARTICLES (7,54 €)'), findsOneWidget);
    await tester.tap(find.textContaining('IMPORTER 3 ARTICLES'));
    await _settle(tester);

    final imported = result()!;
    expect(imported.first.price, 5.34);
    expect(imported.length, 3);
    expect(imported.map((i) => i.id).toSet().length, 3);
    expect(imported.every((i) => i.storeName == 'Leclerc'), isTrue);
    final water = imported.first;
    expect((water.quantity, water.unit), (6.0, 'x 1.5 L'));
    expect(water.unitPrice!.format(), '0,59 €/L');
  });

  testWidgets('confirmation du ticket sans magasin : il faut le choisir avant d\'importer', (tester) async {
    final result = await _openFrom<List<ScannedItem>>(
      tester,
      (context) => showModalBottomSheet<List<ScannedItem>>(
        context: context,
        isScrollControlled: true,
        builder: (_) => TicketConfirmationSheet(
          items: _ticketItems(),
          knownStores: const ['Carrefour', 'Lidl'],
          offService: OpenFoodFactsService(),
        ),
      ),
    );

    expect(find.text('Choisir le magasin du ticket'), findsOneWidget);
    await tester.tap(find.textContaining('IMPORTER 3 ARTICLES'));
    await _settle(tester);
    expect(result(), isNull, reason: 'pas de magasin : import impossible');

    await tester.tap(find.byKey(const ValueKey('ticket_store')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('store_pick_Lidl')));
    await _settle(tester);
    expect(find.text('Ticket de Lidl'), findsOneWidget);

    await tester.tap(find.textContaining('IMPORTER 3 ARTICLES'));
    await _settle(tester);
    expect(result()!.every((i) => i.storeName == 'Lidl'), isTrue);
  });

  group('le ticket qui apprend (v2.11.0)', () {
    setUp(useTallTestScreen);
    tearDown(resetTestScreen);

    final lait = OFFProduct(
      barcode: '123',
      name: 'Lait demi-écrémé',
      brand: 'Lactel',
      categories: const [],
      quantity: 1,
      unit: 'L',
      allergens: const [],
      nutrientLevels: const {},
      nutriments: const {},
      source: ticketMemorySource,
    );
    final baguette = KnownProduct(
      key: productKeyFor(name: 'Baguette tradition', brand: null),
      item: ScannedItem(id: 'b1', name: 'Baguette tradition', price: 1.2, scanDate: DateTime(2026, 11, 28), storeName: 'Lidl'),
      cheapest: StorePrice('Lidl', 1.2, DateTime(2026, 11, 28)),
      stores: const ['Lidl'],
      lastDate: DateTime(2026, 11, 28),
    );

    List<ExtractedTicketItem> lines() => [
          ExtractedTicketItem(
            rawName: 'LAIT DEMI ECR',
            price: 1.05,
            quantity: 2,
            matchedProduct: lait,
            candidates: [lait],
            learned: true,
          ),
          ExtractedTicketItem(rawName: 'BAGUETTE TRADI', price: 1.25, quantity: 1, candidates: const []),
        ];

    testWidgets('ligne reconnue et contenance retenue, contenance ajoutée en un tap', (tester) async {
      final items = lines();
      final result = await _openFrom<List<ScannedItem>>(
        tester,
        (context) => showModalBottomSheet<List<ScannedItem>>(
          context: context,
          isScrollControlled: true,
          builder: (_) => TicketConfirmationSheet(items: items, initialStore: 'Lidl', offService: OpenFoodFactsService()),
        ),
      );

      expect(find.text('1 ligne reconnue grâce à tes tickets précédents'), findsOneWidget);
      expect(find.byKey(const ValueKey('ticket_learned_0')), findsOneWidget);
      expect(find.byKey(const ValueKey('ticket_learned_1')), findsNothing);
      expect(find.descendant(of: find.byKey(const ValueKey('ticket_contents_0')), matching: find.text('1 L')),
          findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('ticket_contents_1')), matching: find.text('+ Contenance')),
          findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('ticket_contents_1')));
      await _settle(tester);
      await tester.enterText(find.byKey(const ValueKey('contents_sheet_amount')), '250');
      await tester.tap(find.byKey(const ValueKey('contents_sheet_unit_g')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('contents_sheet_save')));
      await _settle(tester);
      expect(find.descendant(of: find.byKey(const ValueKey('ticket_contents_1')), matching: find.text('250 g')),
          findsOneWidget);

      await tester.tap(find.textContaining('IMPORTER 2 ARTICLES'));
      await _settle(tester);
      final imported = result()!;
      expect((imported[0].name, imported[0].quantity, imported[0].unit), ('Lait demi-écrémé', 2.0, 'x 1 L'));
      expect((imported[1].name, imported[1].quantity, imported[1].unit), ('BAGUETTE TRADI', 250.0, 'g'));
      expect((items[1].contentsQuantity, items[1].contentsUnit), (250.0, 'g'), reason: 'retenue au ticket suivant');
    });

    testWidgets('associer une ligne : les produits du foyer d\'abord, avec leur contenance', (tester) async {
      final items = lines();
      final result = await _openFrom<List<ScannedItem>>(
        tester,
        (context) => showModalBottomSheet<List<ScannedItem>>(
          context: context,
          isScrollControlled: true,
          builder: (_) => TicketConfirmationSheet(
            items: items,
            initialStore: 'Lidl',
            offService: OpenFoodFactsService(),
            knownProducts: [baguette],
            contentsOf: (product) => product.name == 'Baguette tradition' ? (quantity: 250, unit: 'g') : null,
          ),
        ),
      );

      await tester.tap(find.text('Associer un produit'));
      await _settle(tester);
      expect(find.text('TES PRODUITS'), findsOneWidget);
      expect(find.text('1,20 € chez Lidl'), findsOneWidget);
      await tester.tap(find.byKey(ValueKey('ticket_known_${baguette.key}')));
      await _settle(tester);

      expect(find.descendant(of: find.byKey(const ValueKey('ticket_contents_1')), matching: find.text('250 g')),
          findsOneWidget);
      await tester.tap(find.textContaining('IMPORTER 2 ARTICLES'));
      await _settle(tester);
      final bread = result()![1];
      expect((bread.name, bread.barcode, bread.quantity, bread.unit), ('Baguette tradition', null, 250.0, 'g'));
      expect(productKeyOf(bread), baguette.key, reason: 'même produit que celui du foyer');
    });
  });

  testWidgets('bascule code-barres / ticket', (tester) async {
    bool? barcodeMode;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: ScanModeSelector(isBarcodeMode: true, onChanged: (value) => barcodeMode = value)),
    ));
    await tester.tap(find.text('Ticket'));
    expect(barcodeMode, isFalse);
    await tester.tap(find.text('Code-barres'));
    expect(barcodeMode, isTrue);
  });

  group('choix du magasin', () {
    testWidgets('un tap sur un magasin connu le choisit', (tester) async {
      final result = await _openFrom<String>(
        tester,
        (context) => showStorePickerSheet(context, stores: const ['Carrefour', 'Leclerc'], current: 'Leclerc'),
      );
      expect(find.text('Dans quel magasin ?'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('store_pick_Carrefour')));
      await _settle(tester);
      expect(result(), 'Carrefour');
    });

    testWidgets('« Autre magasin » : un nom tapé', (tester) async {
      final result = await _openFrom<String>(
        tester,
        (context) => showStorePickerSheet(context, stores: const ['Carrefour']),
      );
      await tester.enterText(find.byKey(const ValueKey('store_pick_other')), '  Lidl Bastille ');
      await tester.tap(find.byKey(const ValueKey('store_pick_other_confirm')));
      await _settle(tester);
      expect(result(), 'Lidl Bastille');
    });
  });
}
