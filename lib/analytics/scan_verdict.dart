// Verdict du Résultat du scan, en une phrase : est-ce un bon prix ici, ou
// combien de moins ailleurs ? Plus l'évolution du prix dans ce magasin et le
// garde-fou contre les fautes de frappe.
import '../utils/dates.dart';
import '../utils/price_format.dart';
import 'store_comparison.dart';
import 'store_price_rows.dart';

/// Écart avec le prix de référence au-delà duquel on fait confirmer le prix
/// saisi (12,50 au lieu de 1,25)
const double unusualPriceRatio = 0.30;

/// Couleur du verdict
enum VerdictTone { good, warning, bad, neutral }

class ScanVerdict {
  final VerdictTone tone;

  /// La phrase en gros (« Bon prix ici », « 0,14 € moins cher chez Leclerc »)
  final String headline;

  /// Une ligne d'explication sous la phrase
  final String? detail;

  /// Évolution du prix saisi par rapport au dernier relevé ici
  /// (« +0,20 € (+8 %) depuis le 12/11 ici »), `null` sans prix saisi ou sans relevé ici
  final String? evolution;
  final VerdictTone evolutionTone;

  const ScanVerdict({
    required this.tone,
    required this.headline,
    this.detail,
    this.evolution,
    this.evolutionTone = VerdictTone.neutral,
  });

  /// Verdict pour [currentStore] avec le prix [typedPrice] (sinon le dernier
  /// prix relevé ici). `null` si le produit n'a jamais été relevé.
  static ScanVerdict? calculate(
    ProductStorePrices? prices, {
    String? currentStore,
    double? typedPrice,
    DateTime? now,
  }) {
    if (prices == null) return null;
    final rows = buildStorePriceRows(prices, currentStore: currentStore, typedPrice: typedPrice, now: now);
    if (rows.isEmpty) return null;
    final fresh = rows.where((r) => !r.isStale).toList();
    final best = fresh.firstOrNull;
    final here = currentStore == null ? null : rows.where((r) => r.isCurrentStore).firstOrNull;
    final (tone, headline, detail) = _headline(rows, fresh, best, here, currentStore, now);
    final (evolution, evolutionTone) = _evolution(prices, currentStore, typedPrice);
    return ScanVerdict(
      tone: tone,
      headline: headline,
      detail: detail,
      evolution: evolution,
      evolutionTone: evolutionTone,
    );
  }

  static (VerdictTone, String, String?) _headline(
    List<StorePriceRow> rows,
    List<StorePriceRow> fresh,
    StorePriceRow? best,
    StorePriceRow? here,
    String? currentStore,
    DateTime? now,
  ) {
    // Pas de prix récent ici : on dit seulement où c'est le moins cher
    if (here == null || here.isStale) {
      final ask = currentStore == null ? 'Choisis ton magasin pour comparer.' : 'Saisis le prix ici pour comparer.';
      if (best != null) {
        return (VerdictTone.neutral, 'Le moins cher : ${best.storeName} à ${formatEuros(best.price)}', ask);
      }
      // Que des prix anciens : le moins cher d'entre eux, à vérifier
      final cheapestOld = rows.first;
      return (
        VerdictTone.neutral,
        'Le moins cher connu : ${cheapestOld.storeName} à ${formatEuros(cheapestOld.price)}',
        'Prix ancien (${formatAge(cheapestOld.date!, now)}), à vérifier. $ask',
      );
    }

    switch (here.role) {
      case StorePriceRole.alone:
        // Seul prix récent : un prix ancien moins cher ailleurs reste utile à savoir
        final cheaperOld = rows.where((r) => r.isStale && r.price < here.price - 0.009).firstOrNull;
        if (cheaperOld != null) {
          return (
            VerdictTone.warning,
            'Moins cher chez ${cheaperOld.storeName} ${formatAge(cheaperOld.date!, now)}',
            '${formatEuros(cheaperOld.price)} : prix ancien, à vérifier.',
          );
        }
        return (
          VerdictTone.neutral,
          'Pas encore comparé',
          'Scanne-le dans un autre magasin pour savoir où il est moins cher.',
        );
      case StorePriceRole.best:
        final allSame = fresh.every((r) => r.role == StorePriceRole.best);
        return (
          VerdictTone.good,
          'Bon prix ici',
          allSame ? 'Même prix dans tes ${fresh.length} magasins.' : 'Le moins cher de tes ${fresh.length} magasins.',
        );
      case StorePriceRole.other:
        return (
          VerdictTone.warning,
          '${formatEuros(here.diff)} moins cher chez ${best!.storeName}',
          '${formatEuros(best.price)} là-bas, ${formatEuros(here.price)} ici.',
        );
      case StorePriceRole.avoid:
        return (
          VerdictTone.bad,
          '${formatEuros(here.diff)} moins cher chez ${best!.storeName}',
          'Ici, c\'est le plus cher de tes ${fresh.length} magasins.',
        );
      case StorePriceRole.stale:
        throw StateError('prix ancien traité plus haut');
    }
  }

  /// Prix saisi contre le dernier relevé dans ce magasin
  static (String?, VerdictTone) _evolution(ProductStorePrices prices, String? currentStore, double? typedPrice) {
    if (typedPrice == null || currentStore == null) return (null, VerdictTone.neutral);
    final last = prices.storePrices.where((p) => p.storeName == currentStore).firstOrNull;
    if (last == null) return (null, VerdictTone.neutral);
    final since = '${last.date.day}/${last.date.month}';
    final diff = typedPrice - last.price;
    if (diff.abs() <= 0.009) return ('Même prix que le $since ici', VerdictTone.neutral);
    final percent = last.price > 0 ? diff / last.price * 100 : 0.0;
    final percentText = percent.abs() < 1 ? '' : ' (${formatSignedPercent(percent)})';
    return (
      '${formatSignedEuros(diff)}$percentText depuis le $since ici',
      diff > 0 ? VerdictTone.bad : VerdictTone.good,
    );
  }

  /// Prix de référence si [typed] s'en écarte de plus de [unusualPriceRatio] :
  /// le dernier prix relevé dans [store], sinon le plus récent ailleurs.
  /// `null` si le prix paraît normal ou s'il n'y a rien à quoi le comparer.
  static StorePrice? unusualPrice(ProductStorePrices? prices, {required String? store, required double typed}) {
    if (prices == null || prices.storePrices.isEmpty) return null;
    final reference = prices.storePrices.where((p) => p.storeName == store).firstOrNull ??
        prices.storePrices.reduce((a, b) => b.date.isAfter(a.date) ? b : a);
    if (reference.price <= 0) return null;
    return (typed - reference.price).abs() / reference.price > unusualPriceRatio ? reference : null;
  }
}
