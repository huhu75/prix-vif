import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prix_vif/models.dart';
import 'package:prix_vif/services/open_food_facts_service.dart';
import 'package:prix_vif/widgets/scan/scan_mode_selector.dart';
import 'package:prix_vif/widgets/scan/store_picker_sheet.dart';
import 'package:prix_vif/widgets/scan/ticket_confirmation_sheet.dart';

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
    await tester.tap(find.textContaining('IMPORTER 3 ARTICLES'));
    await _settle(tester);

    final imported = result()!;
    expect(imported.length, 3);
    expect(imported.map((i) => i.id).toSet().length, 3);
    expect(imported.every((i) => i.storeName == 'Leclerc'), isTrue);
    final water = imported.first;
    expect((water.quantity, water.unit), (6.0, 'x 1.5 L'));
    expect(water.unitPrice!.format(), '0.59 €/L');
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
