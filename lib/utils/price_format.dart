// Montants affichés à la française, partout dans l'app : virgule décimale
// (« 1,20 € »). Les champs de saisie acceptent la virgule comme le point.

/// Nombre à 2 décimales avec une virgule (« 1,20 »), sans symbole
String formatPriceNumber(double value) => value.toStringAsFixed(2).replaceAll('.', ',');

/// Montant en euros (« 22,76 € »)
String formatEuros(double value) => '${formatPriceNumber(value)} €';

/// Écart signé en euros (« +0,30 € », « −0,14 € »)
String formatSignedEuros(double value) => '${value >= 0 ? '+' : '−'}${formatPriceNumber(value.abs())} €';

/// Pourcentage signé arrondi (« +10 % », « −5 % »)
String formatSignedPercent(double value) => '${value >= 0 ? '+' : '−'}${value.abs().round()} %';
