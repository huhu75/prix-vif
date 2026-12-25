// « Ton inflation » (v2.13.0) : de combien le panier habituel a augmenté dans
// chaque magasin, sur 3 mois. Les mêmes produits, au même endroit, avant et
// maintenant : seuls des prix réellement relevés comptent, aucun n'est estimé.
import '../models.dart';
import '../utils/dates.dart';
import 'product_observation.dart';
import 'shopping_basket.dart';
import 'store_price_rows.dart';

/// Période regardée, en mois
const int inflationMonths = 3;

/// Un prix relevé jusqu'à 2 semaines avant le début de la période vaut encore
/// pour ce début (sinon un relevé d'il y a 3 mois et 2 jours serait perdu)
const int inflationStartToleranceDays = 14;

/// Écart minimal entre les deux relevés d'un produit : 4 semaines. En dessous,
/// c'est une promo ou une erreur de prix, pas une évolution.
const int minInflationDays = 28;

/// Un produit du panier dans un magasin : son prix avant et maintenant, ramené
/// à un article (une ligne de ticket « 2 × Lait » porte le prix des deux)
class InflationProduct {
  final String productId;
  final String name;
  final String? brand;
  final double before;
  final double after;
  final DateTime beforeDate;
  final DateTime afterDate;

  const InflationProduct({
    required this.productId,
    required this.name,
    this.brand,
    required this.before,
    required this.after,
    required this.beforeDate,
    required this.afterDate,
  });

  double get amount => after - before;
  double get percent => amount / before * 100;
  int get days => daysAgo(beforeDate, afterDate);

  /// Même prix, à un centime près
  bool get isStable => amount.abs() < 0.01;
}

/// L'évolution du panier dans un magasin : le total des mêmes produits, avant
/// et maintenant
class StoreInflation {
  final String storeName;

  /// Produits relevés deux fois ici, de la plus forte hausse à la plus forte
  /// baisse (en euros : ce qui pèse le plus dans le total)
  final List<InflationProduct> products;

  const StoreInflation({required this.storeName, required this.products});

  double get totalBefore => products.fold(0.0, (sum, p) => sum + p.before);
  double get totalAfter => products.fold(0.0, (sum, p) => sum + p.after);
  double get amount => totalAfter - totalBefore;
  double get percent => amount / totalBefore * 100;

  /// Moins d'un demi pour cent d'écart : « +0 % » ne veut rien dire
  bool get isStable => percent.abs() < 0.5;
  bool get isIncrease => !isStable && amount > 0;

  /// Période vraiment couverte, en mois (médiane des produits, de 1 à
  /// [inflationMonths]) : on n'annonce pas 3 mois quand les relevés en ont un
  int get months {
    final days = products.map((p) => p.days).toList()..sort();
    return (days[days.length ~/ 2] / 30).round().clamp(1, inflationMonths);
  }
}

/// « Ton inflation » : l'évolution du panier habituel, magasin par magasin
class BasketInflation {
  /// Magasins avec au moins [minProducts] produits comparés, de la plus forte
  /// hausse à la plus forte baisse
  final List<StoreInflation> stores;

  /// Magasins qui ont des produits comparés, mais pas encore assez pour conclure
  final List<String> pendingStores;

  const BasketInflation({this.stores = const [], this.pendingStores = const []});

  /// Même exigence que « Où faire mes courses ? » : sur un ou deux produits,
  /// c'est du hasard
  static const int minProducts = ShoppingBasketAnalysis.minCommonProducts;

  bool get isConclusive => stores.isNotEmpty;

  /// Un produit compte dans un magasin s'il y a été relevé au début de la
  /// période (sinon son premier relevé depuis) et récemment (un prix de plus
  /// de [stalePriceDays] jours ne dit rien d'aujourd'hui).
  static BasketInflation calculate(List<ScanSession> sessions, {DateTime? now}) {
    final today = now ?? appNow();
    final start = DateTime(today.year, today.month - inflationMonths, today.day);
    final byStore = <String, List<InflationProduct>>{};

    final groups = groupByProduct(
      ProductObservation.fromSessions(sessions).where((o) => o.storeName != null && o.price > 0),
    );
    for (final observations in groups.values) {
      final histories = <String, List<ProductObservation>>{};
      for (final o in observations) {
        histories.putIfAbsent(o.storeName!, () => []).add(o);
      }
      for (final MapEntry(key: store, value: history) in histories.entries) {
        final product = _compare(history, start: start, today: today);
        if (product != null) byStore.putIfAbsent(store, () => []).add(product);
      }
    }

    final stores = <StoreInflation>[];
    final pending = <String>[];
    for (final MapEntry(key: store, value: products) in byStore.entries) {
      if (products.length < minProducts) {
        pending.add(store);
        continue;
      }
      products.sort((a, b) {
        final byAmount = b.amount.compareTo(a.amount);
        return byAmount != 0 ? byAmount : a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
      stores.add(StoreInflation(storeName: store, products: products));
    }
    stores.sort((a, b) {
      final byPercent = b.percent.compareTo(a.percent);
      return byPercent != 0 ? byPercent : a.storeName.compareTo(b.storeName);
    });
    return BasketInflation(stores: stores, pendingStores: pending..sort());
  }

  /// Le prix d'avant et celui de maintenant d'un produit dans un magasin,
  /// `null` s'il n'y a pas deux relevés qui se comparent
  static InflationProduct? _compare(
    List<ProductObservation> history, {
    required DateTime start,
    required DateTime today,
  }) {
    final sorted = [...history]..sort((a, b) => a.date.compareTo(b.date));
    final latest = sorted.last;
    if (isStalePrice(latest.date, today)) return null;

    ProductObservation? reference;
    for (final o in sorted) {
      final day = DateTime(o.date.year, o.date.month, o.date.day);
      if (day.isAfter(start)) {
        reference ??= o;
        break;
      }
      // Le plus proche du début de la période l'emporte
      if (daysAgo(day, start) <= inflationStartToleranceDays) reference = o;
    }
    if (reference == null || daysAgo(reference.date, latest.date) < minInflationDays) return null;

    return InflationProduct(
      productId: latest.productId,
      name: latest.item.name,
      brand: latest.item.brand,
      before: reference.pricePerArticle,
      after: latest.pricePerArticle,
      beforeDate: reference.date,
      afterDate: latest.date,
    );
  }
}
