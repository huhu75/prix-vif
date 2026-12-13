// Analyse de la liste de courses (v2.5.0) : où acheter chaque produit de la
// liste au moins cher. Mêmes règles que le panier habituel (v2.1.1) : seuls les
// prix réellement relevés comptent, aucun n'est estimé, et la conclusion
// demande au moins [ShoppingBasketAnalysis.minCommonProducts] produits comparés.
import '../models.dart';
import '../models/hive_models.dart';
import '../utils/unit_price.dart';
import 'product_observation.dart';
import 'shopping_basket.dart' show ShoppingBasketAnalysis;

/// Un article de la liste de courses, avec ses derniers prix relevés par magasin
class ShoppingListEntry {
  final ShoppingListItem item;

  /// Dernier prix relevé dans chaque magasin (sans magasin = ignoré)
  final Map<String, double> latestPriceByStore;

  /// Prix au kg / L / unité de ces derniers prix, quand la contenance est connue
  final Map<String, UnitPrice> unitPriceByStore;

  ShoppingListEntry({required this.item, required this.latestPriceByStore, this.unitPriceByStore = const {}});

  /// Prix au kg / L / unité chez le magasin le moins cher, `null` si inconnu
  UnitPrice? get cheapestUnitPrice => latestPriceByStore.isEmpty ? null : unitPriceByStore[cheapest.key];

  /// Relevé dans au moins deux magasins : il permet de les comparer
  bool get isCompared => latestPriceByStore.length >= 2;

  /// Magasin le moins cher pour ce produit
  MapEntry<String, double> get cheapest =>
      latestPriceByStore.entries.reduce((a, b) => b.value < a.value ? b : a);

  /// Prix total pour la quantité souhaitée chez [store], `null` si pas de prix connu
  double? totalAt(String store) {
    final price = latestPriceByStore[store];
    return price == null ? null : price * item.quantity;
  }

  double get cheapestTotal => cheapest.value * item.quantity;
}

/// Un magasin face à la liste : ce qu'il couvre et ce qui lui manque
class StoreListCost {
  final String storeName;

  /// Articles de la liste avec un prix relevé ici
  final List<ShoppingListEntry> covered;

  /// Articles de la liste sans prix connu ici
  final List<ShoppingListEntry> missing;

  /// Total chez ce magasin, sur les articles couverts (prix relevés × quantité)
  final double total;

  StoreListCost({
    required this.storeName,
    required this.covered,
    required this.missing,
    required this.total,
  });

  int get coveredCount => covered.length;
}

/// Synthèse de la liste de courses : meilleur magasin unique, panier panaché,
/// économie, magasins triés pour les barres, produits sans prix connu.
class ShoppingListAnalysis {
  /// Articles de la liste, dans l'ordre de la liste
  final List<ShoppingListEntry> entries;

  /// Magasins triés pour l'affichage : plus de produits couverts d'abord,
  /// puis total croissant (le premier est le meilleur magasin unique)
  final List<StoreListCost> stores;

  /// Panier panaché : magasin → articles à y acheter (articles comparés,
  /// chacun là où il est le moins cher)
  final Map<String, List<ShoppingListEntry>> optimalPlan;

  /// Articles sans aucun prix relevé (dans aucun magasin)
  final List<ShoppingListEntry> unknownPrice;

  ShoppingListAnalysis({
    required this.entries,
    required this.stores,
    required this.optimalPlan,
    required this.unknownPrice,
  });

  /// Articles relevés dans au moins deux magasins
  List<ShoppingListEntry> get compared => entries.where((e) => e.isCompared).toList();

  /// Meilleur magasin unique : couvre le plus d'articles, total le plus bas à égalité
  StoreListCost get bestSingleStore => stores.first;

  /// Total du meilleur magasin unique, restreint aux articles comparés qu'il couvre
  double get singleTotalOnCompared {
    final best = bestSingleStore;
    return compared
        .where((e) => e.latestPriceByStore.containsKey(best.storeName))
        .fold(0.0, (sum, e) => sum + e.totalAt(best.storeName)!);
  }

  /// Total du panier panaché sur le même sous-ensemble d'articles comparés
  double get optimalTotalOnCompared => compared
        .where((e) => e.latestPriceByStore.containsKey(bestSingleStore.storeName))
        .fold(0.0, (sum, e) => sum + e.cheapestTotal);

  /// Économie du panier panaché par rapport au meilleur magasin unique,
  /// sur les articles comparés couverts par ce magasin
  double get savingVsSingleStore => singleTotalOnCompared - optimalTotalOnCompared;

  /// Total du panier panaché complet : meilleur prix connu × quantité pour
  /// chaque article qui a au moins un prix relevé
  double get optimalTotal => entries
      .where((e) => e.latestPriceByStore.isNotEmpty)
      .fold(0.0, (sum, e) => sum + e.cheapestTotal);

  /// Total du meilleur magasin unique sur tous les articles qu'il couvre
  double get singleTotal => bestSingleStore.total;

  /// Assez d'articles comparés pour conclure (même règle que le panier)
  bool get isConclusive => compared.length >= ShoppingBasketAnalysis.minCommonProducts;

  /// Analyse la liste de courses à partir des sessions relevées
  static ShoppingListAnalysis calculate(List<ScanSession> sessions, List<ShoppingListItem> list) {
    final groups = groupByProduct(
      ProductObservation.fromSessions(sessions).where((o) => o.storeName != null),
    );

    final entries = [
      for (final item in list)
        () {
          final observations = groups[item.productKey] ?? const <ProductObservation>[];
          final latest = latestByStore(observations);
          final size = productPackageSize(observations);
          return ShoppingListEntry(
            item: item,
            latestPriceByStore: {for (final entry in latest.entries) entry.key: entry.value.price},
            unitPriceByStore: {
              for (final entry in latest.entries) entry.key: ?unitPriceOf(entry.value, size),
            },
          );
        }(),
    ];

    final storeNames = {for (final e in entries) ...e.latestPriceByStore.keys};
    final stores = [
      for (final store in storeNames)
        () {
          final covered = entries.where((e) => e.latestPriceByStore.containsKey(store)).toList();
          return StoreListCost(
            storeName: store,
            covered: covered,
            missing: entries.where((e) => !e.latestPriceByStore.containsKey(store)).toList(),
            total: covered.fold(0.0, (sum, e) => sum + e.totalAt(store)!),
          );
        }(),
    ]..sort((a, b) {
        final byCoverage = b.coveredCount.compareTo(a.coveredCount);
        return byCoverage != 0 ? byCoverage : a.total.compareTo(b.total);
      });

    final compared = entries.where((e) => e.isCompared).toList();
    final plan = <String, List<ShoppingListEntry>>{};
    for (final entry in compared) {
      plan.putIfAbsent(entry.cheapest.key, () => []).add(entry);
    }

    return ShoppingListAnalysis(
      entries: entries,
      stores: stores,
      optimalPlan: plan,
      unknownPrice: entries.where((e) => e.latestPriceByStore.isEmpty).toList(),
    );
  }
}
