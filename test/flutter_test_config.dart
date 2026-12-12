import 'dart:async';

import 'package:prix_vif/utils/dates.dart';

/// Configuration commune à tous les tests
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  // Date du jour figée : l'âge des prix (« il y a 5 j », prix ancien) ne
  // dépend pas du jour où les tests tournent
  appNow = () => DateTime(2026, 12, 1);
  await testMain();
}
