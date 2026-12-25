// Un magasin et tout ce qui y a été relevé : son prix ici, et ce qu'il vaut
// face aux autres magasins (mêmes règles que le comparatif d'un produit : un
// prix ancien ne désigne ni le moins cher, ni un magasin plus cher).
import '../models.dart';
import 'product_observation.dart';
import 'store_comparison.dart';
import 'store_price_rows.dart';

/// Ce que vaut un produit dans ce magasin
enum StoreProductStatus {
  /// Le moins cher ici, parmi les magasins où il a été relevé
  best,

  /// Moins cher dans un autre magasin
  cheaperElsewhere,

  /// Aucun prix récent ailleurs : rien à comparer
  onlyHere,

  /// Prix d'ici trop ancien pour comparer
  stale,
}

/// Un produit relevé dans le magasin
class StoreProduct {
  final ProductStorePrices product;
  final StoreProductStatus status;

  /// Sa ligne dans le comparatif : prix, prix au kg / L et date du dernier relevé ici
  final StorePriceRow here;

  /// L'autre magasin le moins cher, prix récents seulement (`null` : aucun)
  final StorePriceRow? elsewhere;
  final String? imageUrl;

  const StoreProduct({
    required this.product,
    required this.status,
    required this.here,
    this.elsewhere,
    this.imageUrl,
  });

  String get name => product.name;

  /// Écart avec l'autre magasin le moins cher (positif : plus cher ici)
  double get gap => elsewhere == null ? 0 : here.price - elsewhere!.price;
}

/// Tous les produits relevés dans un magasin
class StoreCatalog {
  final String storeName;

  /// Rangés par [StoreProductStatus] : le plus gros écart d'abord, puis par nom
  final List<StoreProduct> products;

  const StoreCatalog({required this.storeName, required this.products});

  List<StoreProduct> withStatus(StoreProductStatus status) => products.where((p) => p.status == status).toList();

  /// Produits à prendre ici : les moins chers parmi les magasins comparés
  int get bestCount => withStatus(StoreProductStatus.best).length;

  /// Un catalogue par magasin, celui qui a le plus de produits d'abord
  static List<StoreCatalog> calculate(List<ScanSession> sessions, {DateTime? now}) {
    final observations = groupByProduct(ProductObservation.fromSessions(sessions));
    final byStore = <String, List<StoreProduct>>{};
    for (final product in ProductStorePrices.calculate(sessions)) {
      final rows = buildStorePriceRows(product, now: now);
      final imageUrl = productImageUrl(observations[product.productKey] ?? const []);
      for (final here in rows) {
        // Les lignes récentes viennent d'abord, de la moins chère à la plus chère
        final others = rows.where((r) => !r.isStale && r.storeName != here.storeName);
        byStore.putIfAbsent(here.storeName, () => []).add(StoreProduct(
              product: product,
              here: here,
              elsewhere: others.isEmpty ? null : others.first,
              imageUrl: imageUrl,
              status: switch (here.role) {
                StorePriceRole.best => StoreProductStatus.best,
                StorePriceRole.avoid || StorePriceRole.other => StoreProductStatus.cheaperElsewhere,
                StorePriceRole.alone => StoreProductStatus.onlyHere,
                StorePriceRole.stale => StoreProductStatus.stale,
              },
            ));
      }
    }

    int byName(String a, String b) => a.toLowerCase().compareTo(b.toLowerCase());
    return [
      for (final entry in byStore.entries)
        StoreCatalog(
          storeName: entry.key,
          products: entry.value
            ..sort((a, b) {
              final byStatus = a.status.index.compareTo(b.status.index);
              if (byStatus != 0) return byStatus;
              final byGap = a.status == StoreProductStatus.stale ? 0 : b.gap.abs().compareTo(a.gap.abs());
              return byGap != 0 ? byGap : byName(a.name, b.name);
            }),
        ),
    ]..sort((a, b) {
        final byCount = b.products.length.compareTo(a.products.length);
        return byCount != 0 ? byCount : byName(a.storeName, b.storeName);
      });
  }

  /// Le catalogue de [storeName], `null` si aucun prix n'y a été relevé
  static StoreCatalog? forStore(List<ScanSession> sessions, String storeName, {DateTime? now}) {
    for (final catalog in calculate(sessions, now: now)) {
      if (catalog.storeName == storeName) return catalog;
    }
    return null;
  }
}
