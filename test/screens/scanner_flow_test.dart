import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:prix_vif/main.dart';
import 'package:prix_vif/screens/scan_screen.dart';
import 'package:prix_vif/widgets/scan/ticket_scan_zone.dart';

import '../helpers/app_test_helpers.dart';

/// Appels reçus par le plugin caméra (mobile_scanner) pendant le test
final List<String> _cameraCalls = [];

void _recordCameraCalls() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
    const MethodChannel('dev.steenbakker.mobile_scanner/scanner/method'),
    (call) async {
      _cameraCalls.add(call.method);
      return null;
    },
  );
}

/// Bouton Appareil photo / Galerie du mode ticket
bool _ticketButtonEnabled(WidgetTester tester, String label) => tester
    .widget<ButtonStyleButton>(find.ancestor(
      of: find.text(label),
      matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
    ))
    .enabled;

void main() {
  setUpAll(() async {
    await initializeDateFormatting('fr_FR', null);
  });

  group('Scanner plein écran', () {
    setUpAll(() {
      Hive.init(Directory.systemTemp.createTempSync('prix_vif_scanner_flow_test').path);
    });

    setUp(() {
      mockPluginChannels();
      _cameraCalls.clear();
      _recordCameraCalls();
      useTallTestScreen();
    });

    tearDown(resetTestScreen);

    testWidgets('le bouton Scanner allume la caméra tout de suite, sans choisir de magasin', (tester) async {
      await tester.pumpWidget(const PrixVifApp());
      await settle(tester);

      await tester.tap(find.byKey(const ValueKey('nav_scan')));
      await settle(tester);
      await settle(tester);

      expect(find.byType(ScanScreen), findsOneWidget);
      expect(_cameraCalls, isNotEmpty, reason: 'un seul tap : la caméra démarre');
      // Consigne en bas (ou message clair si la caméra est indisponible)
      expect(find.byKey(const ValueKey('scan_hint')), findsOneWidget);
      expect(find.text('Choisis ton magasin'), findsNothing);
      expect(find.byKey(const ValueKey('scan_from_photo')), findsOneWidget);
    });

    testWidgets('mode ticket : pas de caméra, Appareil photo et Galerie disponibles sans magasin', (tester) async {
      await tester.pumpWidget(const PrixVifApp());
      await settle(tester);
      // Rien de scanné : l'accueil propose de scanner un ticket
      await tester.tap(find.byKey(const ValueKey('home_scan_ticket')));
      await settle(tester);
      await settle(tester);

      expect(find.byType(TicketScanZone), findsOneWidget);
      expect(_ticketButtonEnabled(tester, 'Appareil photo'), isTrue);
      expect(_ticketButtonEnabled(tester, 'Galerie'), isTrue);
      expect(_cameraCalls, isEmpty, reason: 'le mode ticket n\'utilise pas le scanner');
    });

    testWidgets('la bascule passe du code-barres au ticket', (tester) async {
      await tester.pumpWidget(const PrixVifApp());
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('nav_scan')));
      await settle(tester);
      await settle(tester);

      await tester.tap(find.byKey(const ValueKey('scan_mode_ticket')));
      await settle(tester);
      expect(find.byType(TicketScanZone), findsOneWidget);
      expect(find.byKey(const ValueKey('scan_hint')), findsNothing);
    });
  });
}
