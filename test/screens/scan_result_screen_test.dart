import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:prix_vif/analytics/analytics.dart';
import 'package:prix_vif/screens/scan_result_screen.dart';
import 'package:prix_vif/services/open_food_facts_service.dart';
import 'package:prix_vif/theme.dart';

/// Le bouton Enregistrer (MagicButton) s'anime en boucle : pas de pumpAndSettle
Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

final _milk = OFFProduct(
  barcode: '123',
  name: 'Lait demi-écrémé',
  brand: 'Lactel',
  nutriscore: 'b',
  categories: const ['Milks'],
  quantity: 1,
  unit: 'L',
  allergens: const [],
  nutrientLevels: const {},
  nutriments: const {},
);

final _milkPrices = ProductStorePrices(
  productKey: 'bc_123',
  productId: '123',
  name: 'Lait demi-écrémé',
  storePrices: [
    StorePrice('Lidl', 0.95, DateTime(2026, 11, 20)),
    StorePrice('Carrefour', 1.09, DateTime(2026, 11, 21)),
    StorePrice('Monoprix', 1.35, DateTime(2026, 11, 22)),
  ],
);

void main() {
  /// Ouvre le Résultat du scan et renvoie une fonction lisant ce qu'il a retourné
  Future<ScanResultAction? Function()> open(WidgetTester tester, ScanResultScreen screen) async {
    ScanResultAction? result;
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.theme,
      home: Builder(
        builder: (context) => Scaffold(
          body: ElevatedButton(
            onPressed: () async => result = await Navigator.of(context).push<ScanResultAction>(
              MaterialPageRoute(builder: (_) => screen),
            ),
            child: const Text('scan'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('scan'));
    await _settle(tester);
    return () => result;
  }

  testWidgets('produit connu : comparatif dès le scan, magasin pré-rempli, prix puis Enregistrer', (tester) async {
    final result = await open(
      tester,
      ScanResultScreen(barcode: '123', product: _milk, knownPrices: _milkPrices, initialStore: 'Monoprix'),
    );

    expect(find.text('PRODUIT RECONNU'), findsWidgets);
    expect(find.text('Déjà vu dans 3 magasins'), findsOneWidget);
    expect(find.text('1 L'), findsOneWidget);
    // Verdict tout de suite, en haut, sans rien saisir : Monoprix est le plus cher
    expect(find.text('0,40 € moins cher chez Lidl'), findsOneWidget);
    expect(find.text('Ici, c\'est le plus cher de tes 3 magasins.'), findsOneWidget);
    expect(find.byKey(const ValueKey('store_prices_verdict')), findsNothing, reason: 'pas de doublon dans le comparatif');
    expect(find.text('chez Monoprix'), findsOneWidget);

    // Pas de prix : Enregistrer ne fait rien
    await tester.tap(find.byKey(const ValueKey('scan_result_save')));
    await _settle(tester);
    expect(result(), isNull);

    await tester.enterText(find.byKey(const ValueKey('scan_result_price')), '0,89');
    await tester.pump();
    expect(find.text('Bon prix ici'), findsOneWidget);
    expect(find.text('−0,46 € (−34 %) depuis le 22/11 ici'), findsOneWidget);
    // Prix au litre : sous le produit et sur la ligne du magasin dans le comparatif
    expect(find.text('0,89 €/L'), findsNWidgets(2));
    expect(find.byKey(const ValueKey('store_price_unit_Monoprix')), findsOneWidget);

    // −34 % par rapport au dernier relevé : le garde-fou fait confirmer
    await tester.tap(find.byKey(const ValueKey('scan_result_save')));
    await _settle(tester);
    expect(find.text('0,89 € ?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('price_check_confirm')));
    await _settle(tester);
    final saved = result() as ScanSaved;
    expect((saved.price, saved.store), (0.89, 'Monoprix'));
  });

  testWidgets('prix inchangé : « Toujours 1,09 € » puis Enregistrer, sans clavier', (tester) async {
    final result = await open(
      tester,
      ScanResultScreen(barcode: '123', product: _milk, knownPrices: _milkPrices, initialStore: 'Carrefour'),
    );
    expect(find.text('Toujours 1,09 €'), findsOneWidget);
    expect(find.text('relevé il y a 10 j'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('scan_result_same_price')));
    await tester.pump();
    expect(find.text('Même prix que le 21/11 ici'), findsOneWidget);
    expect(find.byKey(const ValueKey('scan_result_same_price')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('scan_result_save')));
    await _settle(tester);
    final saved = result() as ScanSaved;
    expect((saved.price, saved.store), (1.09, 'Carrefour'));
  });

  testWidgets('garde-fou : 10,90 au lieu de 1,09, « Corriger » revient au prix', (tester) async {
    final result = await open(
      tester,
      ScanResultScreen(barcode: '123', product: _milk, knownPrices: _milkPrices, initialStore: 'Carrefour'),
    );
    await tester.enterText(find.byKey(const ValueKey('scan_result_price')), '10,90');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('scan_result_save')));
    await _settle(tester);
    expect(find.text('10,90 € ?'), findsOneWidget);
    expect(find.textContaining('Dernier relevé : 1,09 € chez Carrefour'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('price_check_fix')));
    await _settle(tester);
    expect(result(), isNull, reason: 'rien d\'enregistré');
    expect(find.text('10,90 € ?'), findsNothing);

    await tester.enterText(find.byKey(const ValueKey('scan_result_price')), '1,15');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('scan_result_save')));
    await _settle(tester);
    final saved = result() as ScanSaved;
    expect((saved.price, saved.store), (1.15, 'Carrefour'));
  });

  testWidgets('sans magasin connu : il faut le choisir, d\'un tap', (tester) async {
    final result = await open(
      tester,
      ScanResultScreen(barcode: '123', product: _milk, knownStores: const ['Carrefour', 'Lidl']),
    );

    expect(find.text('Choisir le magasin'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('scan_result_price')), '1.10');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('scan_result_save')));
    await _settle(tester);
    expect(result(), isNull, reason: 'pas de magasin');

    await tester.tap(find.byKey(const ValueKey('scan_result_store')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('store_pick_Lidl')));
    await _settle(tester);
    expect(find.text('chez Lidl'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('scan_result_save')));
    await _settle(tester);
    final saved = result() as ScanSaved;
    expect((saved.price, saved.store), (1.10, 'Lidl'));
  });

  testWidgets('produit inconnu : le code-barres et le prix à saisir', (tester) async {
    await open(tester, const ScanResultScreen(barcode: '999', initialStore: 'Lidl'));

    expect(find.text('PRODUIT INCONNU'), findsWidgets);
    expect(find.text('Produit inconnu'), findsOneWidget);
    expect(find.textContaining('Code-barres 999'), findsOneWidget);
    expect(find.text('Déjà vu dans 3 magasins'), findsNothing);
  });

  testWidgets('produit inconnu : nom et contenance saisis, prix au kg, enregistrés avec le prix', (tester) async {
    final result = await open(tester, const ScanResultScreen(barcode: '999', initialStore: 'Lidl'));
    expect(find.byKey(const ValueKey('scan_result_find_product')), findsNothing, reason: 'pas de recherche fournie');

    await tester.enterText(find.byKey(const ValueKey('scan_result_name')), 'Sablés de Retz');
    await tester.enterText(find.byKey(const ValueKey('scan_result_amount')), '250');
    await tester.tap(find.byKey(const ValueKey('scan_result_unit_g')));
    await tester.enterText(find.byKey(const ValueKey('scan_result_price')), '2,10');
    await tester.pump();
    expect(find.text('soit 8,40 €/kg'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('scan_result_save')));
    await _settle(tester);
    final saved = result() as ScanSaved;
    expect((saved.price, saved.product?.name, saved.product?.barcode), (2.10, 'Sablés de Retz', '999'));
    expect((saved.product?.quantity, saved.product?.unit), (250.0, 'g'));
  });

  testWidgets('produit connu sans contenance : « Ajouter la contenance », facultative, enregistrée avec le prix',
      (tester) async {
    final pasta = OFFProduct(
      barcode: '456',
      name: 'Coquillettes',
      brand: 'Panzani',
      categories: const [],
      allergens: const [],
      nutrientLevels: const {},
      nutriments: const {},
    );
    final prices = ProductStorePrices(
      productKey: 'bc_456',
      productId: '456',
      name: 'Coquillettes',
      storePrices: [
        StorePrice('Lidl', 0.90, DateTime(2026, 11, 20)),
        StorePrice('Leclerc', 1.10, DateTime(2026, 11, 21)),
      ],
    );
    final result = await open(
      tester,
      ScanResultScreen(barcode: '456', product: pasta, knownPrices: prices, initialStore: 'Leclerc'),
    );

    // Rien à remplir d'office : un lien seulement
    expect(find.byKey(const ValueKey('scan_result_amount')), findsNothing);
    expect(find.byKey(const ValueKey('store_price_unit_Lidl')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('scan_result_add_contents')));
    await tester.pump();
    await tester.enterText(find.byKey(const ValueKey('scan_result_amount')), '500');
    await tester.tap(find.byKey(const ValueKey('scan_result_unit_g')));
    await tester.pump();

    // Le comparatif passe au kg
    expect(find.text('1,80 €/kg'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('scan_result_price')), '1,05');
    await tester.pump();
    expect(find.text('soit 2,10 €/kg'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('scan_result_save')));
    await _settle(tester);
    final saved = result() as ScanSaved;
    expect((saved.price, saved.product?.name, saved.product?.barcode), (1.05, 'Coquillettes', '456'));
    expect((saved.product?.quantity, saved.product?.unit), (500.0, 'g'));
  });

  testWidgets('produit connu avec sa contenance : pas de « Ajouter la contenance »', (tester) async {
    await open(tester, ScanResultScreen(barcode: '123', product: _milk, knownPrices: _milkPrices));
    expect(find.byKey(const ValueKey('scan_result_add_contents')), findsNothing);
    expect(find.text('1 L'), findsOneWidget);
    expect(find.byKey(const ValueKey('store_price_unit_Lidl')), findsOneWidget);
  });

  testWidgets('produit inconnu laissé sans nom : le prix s\'enregistre quand même', (tester) async {
    final result = await open(tester, const ScanResultScreen(barcode: '999', initialStore: 'Lidl'));
    await tester.enterText(find.byKey(const ValueKey('scan_result_price')), '2,10');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('scan_result_save')));
    await _settle(tester);
    final saved = result() as ScanSaved;
    expect(saved.price, 2.10);
    expect(saved.product, isNull);
  });

  testWidgets('« Chercher sa fiche » : la fiche choisie garde le code-barres scanné', (tester) async {
    String? searched;
    final result = await open(
      tester,
      ScanResultScreen(
        barcode: '999',
        initialStore: 'Lidl',
        searchProducts: (query) async {
          searched = query;
          return [_milk];
        },
      ),
    );
    await tester.enterText(find.byKey(const ValueKey('scan_result_name')), 'lait lactel');
    await tester.tap(find.byKey(const ValueKey('scan_result_find_product')));
    await _settle(tester);
    expect(find.text('Trouver ce produit'), findsOneWidget);
    expect(searched, 'lait lactel');
    await tester.tap(find.byKey(const ValueKey('off_match_result_0')));
    await _settle(tester);

    expect(find.text('PRODUIT RECONNU'), findsWidgets);
    expect(find.text('Lait demi-écrémé'), findsOneWidget);
    expect(find.byKey(const ValueKey('scan_result_change_product')), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('scan_result_price')), '0,99');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('scan_result_save')));
    await _settle(tester);
    final saved = result() as ScanSaved;
    expect((saved.product?.name, saved.product?.barcode, saved.product?.unit), ('Lait demi-écrémé', '999', 'L'));
  });

  testWidgets('nouveau produit sans code-barres : il faut un nom', (tester) async {
    final result = await open(tester, const ScanResultScreen(barcode: '', initialName: 'Bananes', initialStore: 'Lidl'));
    expect(find.text('NOUVEAU PRODUIT'), findsWidgets);
    expect(find.text('Sans code-barres : tu le retrouveras par son nom'), findsOneWidget);
    expect(find.text('Bananes'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('scan_result_name')), '');
    await tester.enterText(find.byKey(const ValueKey('scan_result_price')), '1,99');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('scan_result_save')));
    await _settle(tester);
    expect(result(), isNull, reason: 'sans nom ni code-barres, rien à enregistrer');

    await tester.enterText(find.byKey(const ValueKey('scan_result_name')), 'Bananes bio');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('scan_result_save')));
    await _settle(tester);
    final saved = result() as ScanSaved;
    expect((saved.product?.name, saved.product?.barcode), ('Bananes bio', ''));
  });

  testWidgets('« Scanner le suivant sans enregistrer »', (tester) async {
    final result = await open(
      tester,
      ScanResultScreen(barcode: '123', product: _milk, knownPrices: _milkPrices, initialStore: 'Lidl'),
    );
    await tester.tap(find.byKey(const ValueKey('scan_result_skip')));
    await _settle(tester);
    expect(result(), isA<ScanSkipped>());
  });

  testWidgets('« Dans ma liste » : choisit la quantité puis appelle onAddToList', (tester) async {
    double? addedQty;
    await open(
      tester,
      ScanResultScreen(
        barcode: '123',
        product: _milk,
        knownPrices: _milkPrices,
        initialStore: 'Lidl',
        onAddToList: (q, _) async => addedQty = q,
      ),
    );
    await tester.tap(find.byKey(const ValueKey('scan_result_add_to_list')));
    await _settle(tester);
    expect(find.text('Quelle quantité ?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('list_qty_plus')));
    await _settle(tester);
    await tester.tap(find.byKey(const ValueKey('list_qty_confirm')));
    await _settle(tester);
    expect(addedQty, 2);
  });

  testWidgets('sans onAddToList : pas de bouton « Dans ma liste »', (tester) async {
    await open(tester, ScanResultScreen(barcode: '123', product: _milk, knownPrices: _milkPrices, initialStore: 'Lidl'));
    expect(find.byKey(const ValueKey('scan_result_add_to_list')), findsNothing);
  });
}
