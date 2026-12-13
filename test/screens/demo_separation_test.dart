// Confiance (v2.12.0) : les exemples du premier lancement sont signalés, puis
// retirés tout seuls dès qu'un vrai prix existe, avec « Annuler » (app entière)
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:prix_vif/main.dart';
import 'package:prix_vif/models.dart';
import 'package:prix_vif/services/scan_repository.dart';

import '../helpers/app_test_helpers.dart';

/// Laisse les écritures Hive (vraies E/S) se terminer en faisant avancer l'horloge du test
Future<void> _settleIo(WidgetTester tester) async {
  for (var i = 0; i < 15; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 100));
  }
}

ScanSession _realTicket() => ScanSession(
      id: 'ticket_1',
      date: DateTime(2026, 11, 28),
      storeName: 'Lidl',
      type: 'ticket',
      items: [
        ScannedItem(
          id: 'r1',
          name: 'Beurre doux',
          brand: 'Président',
          price: 2.49,
          scanDate: DateTime(2026, 11, 28),
          barcode: '3228020000000',
          storeName: 'Lidl',
        ),
      ],
    );

void main() {
  late ScanRepository repository;

  setUpAll(() async {
    await initializeDateFormatting('fr_FR', null);
  });

  setUp(() async {
    Hive.init(Directory.systemTemp.createTempSync('prix_vif_demo_separation').path);
    repository = ScanRepository();
    await repository.init();
    for (final session in ScanSession.demoSessions) {
      await repository.saveScan(session);
    }
    await repository.markDemoSeeded();
    mockPluginChannels();
    useTallTestScreen();
  });

  tearDown(() async {
    resetTestScreen();
    await Hive.deleteFromDisk();
  });

  Future<void> openApp(WidgetTester tester) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(const PrixVifApp());
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await _settleIo(tester);
  }

  testWidgets('rien que des exemples : signalés sur l\'Accueil et dans Produits, gardés', (tester) async {
    await openApp(tester);

    expect(repository.hasDemoData, isTrue);
    expect(find.byKey(const ValueKey('home_demo_badge')), findsOneWidget);
    expect(find.textContaining('Ils disparaissent dès ton premier prix enregistré'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('nav_tab_1')));
    await settle(tester);
    expect(find.byKey(const ValueKey('products_demo_banner')), findsOneWidget);
  });

  testWidgets('un vrai prix : les exemples sont retirés tout seuls, « Annuler » les garde', (tester) async {
    await tester.runAsync(() => repository.saveScan(_realTicket()));
    await openApp(tester);

    expect(repository.hasDemoData, isFalse);
    expect((await tester.runAsync(repository.getAllScans))!.map((s) => s.id), ['ticket_1']);
    expect(find.text('Exemples retirés : place à tes vrais prix'), findsOneWidget);
    expect(find.byKey(const ValueKey('home_demo_badge')), findsNothing);

    await tester.runAsync(() => tester.tap(find.byKey(const ValueKey('undo_action'))));
    await _settleIo(tester);
    expect(repository.hasDemoData, isTrue);
    expect(repository.isDemoKept, isTrue);

    // Gardés à la demande : un rechargement (retour du scanner) ne les retire plus
    await tester.tap(find.byKey(const ValueKey('nav_scan')));
    await settle(tester);
    await settle(tester);
    await tester.runAsync(() => tester.tap(find.byKey(const ValueKey('nav_back')).hitTestable()));
    await _settleIo(tester);
    expect(find.byType(PrixVifApp), findsOneWidget);
    expect(repository.hasDemoData, isTrue);
    expect(find.text('Exemples retirés : place à tes vrais prix'), findsNothing);
  });
}
