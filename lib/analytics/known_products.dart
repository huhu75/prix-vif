// Produits déjà relevés par le foyer : leur dernier nom, leur contenance et
// leur prix le moins cher. Sert à reconnaître un produit qu'Open Food Facts ne
// connaît pas (nommé à un scan précédent) et à le retrouver par son nom ou son
// code-barres depuis le scanner.
import '../models.dart';
import '../utils/product_search.dart';
import 'product_observation.dart';
import 'store_comparison.dart';

/// Nom enregistré pour un produit scanné qu'Open Food Facts ne connaît pas et
/// que personne n'a nommé
String placeholderProductName(String barcode) => 'Produit scanné ($barcode)';

/// Vrai pour un nom par défaut (« Produit scanné (123) », « Produit inconnu ») :
/// le produit n'a pas encore de vrai nom
bool isPlaceholderProductName(String name) {
  final text = name.trim();
  return text.isEmpty || text == 'Produit inconnu' || text.startsWith('Produit scanné (');
}

/// Un produit déjà relevé, tel que le foyer le connaît
class KnownProduct {
  /// Clé produit (voir [productKeyOf])
  final String key;

  /// Dernier relevé qui porte un vrai nom, sinon le dernier relevé
  final ScannedItem item;

  /// Contenance d'un article, lue sur le dernier scan de code-barres qui en a
  /// une (celle d'une ligne de ticket peut être un lot) ; `null` si inconnue
  final double? quantity;
  final String? unit;

  /// Le moins cher des derniers prix de chaque magasin, `null` sans magasin
  final StorePrice? cheapest;

  /// Magasins où il a été relevé
  final List<String> stores;
  final DateTime lastDate;

  const KnownProduct({
    required this.key,
    required this.item,
    this.quantity,
    this.unit,
    this.cheapest,
    this.stores = const [],
    required this.lastDate,
  });

  /// Code-barres, `null` pour un produit reconnu par son nom
  String? get barcode => key.startsWith('bc_') ? key.substring(3) : null;

  String get name => item.name;

  /// Marque, sans « Marque inconnue »
  String? get brand {
    final value = item.brand?.trim();
    return value == null || value.isEmpty || value == 'Marque inconnue' ? null : value;
  }

  /// Le produit a reçu un vrai nom (Open Food Facts, ticket ou saisi)
  bool get isNamed => !isPlaceholderProductName(item.name);
}

/// Tous les produits relevés, les plus récents d'abord
List<KnownProduct> knownProducts(List<ScanSession> sessions) {
  final groups = <String, List<(ProductObservation, String)>>{};
  for (final session in sessions) {
    for (final item in session.items) {
      final observation = ProductObservation(item, session);
      groups.putIfAbsent(observation.key, () => []).add((observation, session.type));
    }
  }
  final products = [
    for (final entry in groups.entries) _knownProduct(entry.key, entry.value),
  ]..sort((a, b) => b.lastDate.compareTo(a.lastDate));
  return products;
}

/// Le produit de clé [key] tel que le foyer l'a relevé, `null` s'il ne l'a jamais été
KnownProduct? knownProductFor(List<ScanSession> sessions, String key) {
  final entries = <(ProductObservation, String)>[
    for (final session in sessions)
      for (final item in session.items)
        if (ProductObservation(item, session) case final observation when observation.key == key)
          (observation, session.type),
  ];
  return entries.isEmpty ? null : _knownProduct(key, entries);
}

KnownProduct _knownProduct(String key, List<(ProductObservation, String)> entries) {
  final sorted = [...entries]..sort((a, b) => b.$1.date.compareTo(a.$1.date));
  final named = sorted.where((e) => !isPlaceholderProductName(e.$1.item.name)).firstOrNull ?? sorted.first;
  final withContents = sorted
      .where((e) => e.$2 == 'barcode' && e.$1.item.quantity != null && (e.$1.item.unit?.trim().isNotEmpty ?? false))
      .firstOrNull;
  final latest = latestByStore(sorted.map((e) => e.$1));
  final prices = [for (final o in latest.values) StorePrice(o.storeName!, o.price, o.date)]
    ..sort((a, b) => a.price.compareTo(b.price));
  return KnownProduct(
    key: key,
    item: named.$1.item,
    quantity: withContents?.$1.item.quantity,
    unit: withContents?.$1.item.unit,
    cheapest: prices.firstOrNull,
    stores: [for (final p in prices) p.storeName],
    lastDate: sorted.first.$1.date,
  );
}

/// Les produits relevés qui correspondent à [query] (nom, marque, magasin ou
/// code-barres, sans souci d'accents ni de faute de frappe), les plus
/// pertinents d'abord, au plus [limit]. Les produits sans vrai nom ne
/// ressortent que par leur code-barres.
List<KnownProduct> searchKnownProducts(List<KnownProduct> products, String query, {int limit = 5}) {
  final search = ProductSearchQuery(query);
  if (search.isEmpty) return [];
  final scored = [
    for (final product in products)
      if (search.score(
        name: product.isNamed ? product.name : '',
        brand: product.brand,
        stores: product.isNamed ? product.stores : const [],
        barcode: product.barcode,
      )
          case final score?)
        (product: product, score: score),
  ]..sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      return byScore != 0 ? byScore : b.product.lastDate.compareTo(a.product.lastDate);
    });
  return [for (final entry in scored.take(limit)) entry.product];
}
