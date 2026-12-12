// Âge d'un prix, écrit comme on le dit (« il y a 5 j », « il y a 3 mois »).

/// Date du jour pour l'âge des prix. Les tests la figent
/// (`test/flutter_test_config.dart`) pour ne pas dépendre de la date réelle.
DateTime Function() appNow = DateTime.now;

/// Nombre de jours calendaires entre [date] et [now] (0 = aujourd'hui, jamais négatif)
int daysAgo(DateTime date, [DateTime? now]) {
  final today = now ?? appNow();
  final from = DateTime(date.year, date.month, date.day);
  final to = DateTime(today.year, today.month, today.day);
  final days = to.difference(from).inDays;
  return days < 0 ? 0 : days;
}

/// « aujourd'hui », « hier », « il y a 5 j », « il y a 3 sem. », « il y a 4 mois »,
/// « il y a plus d'un an »
String formatAge(DateTime date, [DateTime? now]) {
  final days = daysAgo(date, now);
  if (days == 0) return 'aujourd\'hui';
  if (days == 1) return 'hier';
  if (days < 14) return 'il y a $days j';
  if (days < 60) return 'il y a ${days ~/ 7} sem.';
  if (days < 365) return 'il y a ${days ~/ 30} mois';
  return 'il y a plus d\'un an';
}
