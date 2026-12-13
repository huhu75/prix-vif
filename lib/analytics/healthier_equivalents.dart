import '../utils/unit_price.dart';
import 'category_comparison.dart';
import 'product_observation.dart';

/// Origine d'un équivalent mieux noté au Nutri-Score
enum EquivalentSource {
  /// Produit déjà relevé par le foyer (avec son meilleur prix connu)
  household,

  /// Produit trouvé sur Open Food Facts, jamais relevé par le foyer
  openFoodFacts,
}

/// Produit candidat issu d'Open Food Facts pour la sélection d'équivalents
class OffEquivalentCandidate {
  final String barcode;
  final String name;
  final String? brand;
  final String? nutriscore;
  final String? imageUrl;
  final double? quantity;
  final String? unit;

  const OffEquivalentCandidate({
    required this.barcode,
    required this.name,
    this.brand,
    this.nutriscore,
    this.imageUrl,
    this.quantity,
    this.unit,
  });
}

/// Équivalent mieux noté au Nutri-Score dans la même catégorie
class HealthierEquivalent {
  final String productKey;
  final String productId;
  final String name;
  final String? brand;
  final String nutriscore;
  final String? imageUrl;
  final EquivalentSource source;

  /// Meilleur prix connu du foyer (null pour un produit Open Food Facts jamais scanné)
  final double? price;
  final String? storeName;
  final UnitPrice? unitPrice;

  /// Code-barres et contenance (pour l'ajout à Ma liste)
  final String? barcode;
  final double? quantity;
  final String? unit;

  const HealthierEquivalent({
    required this.productKey,
    required this.productId,
    required this.name,
    this.brand,
    required this.nutriscore,
    this.imageUrl,
    required this.source,
    this.price,
    this.storeName,
    this.unitPrice,
    this.barcode,
    this.quantity,
    this.unit,
  });

  bool get isHousehold => source == EquivalentSource.household;
}

/// Rang Nutri-Score (`a` = 0 à `e` = 4), ou `null` si inconnu / invalide
int? nutriscoreRank(String? grade) {
  final clean = grade?.trim().toLowerCase();
  return switch (clean) {
    'a' => 0,
    'b' => 1,
    'c' => 2,
    'd' => 3,
    'e' => 4,
    _ => null,
  };
}

/// Indique si le Nutri-Score est D ou E (seuil à partir duquel proposer des équivalents)
bool isPoorNutriscore(String? grade) {
  final rank = nutriscoreRank(grade);
  return rank != null && rank >= 3;
}

/// Indique si [candidate] est strictement meilleur que [current] d'au moins une lettre
bool isBetterNutriscore(String? candidate, String? current) {
  final candidateRank = nutriscoreRank(candidate);
  final currentRank = nutriscoreRank(current);
  return candidateRank != null && currentRank != null && candidateRank < currentRank;
}

/// Sélectionne jusqu'à [maxCount] équivalents mieux notés dans la même catégorie :
/// d'abord les produits déjà relevés par le foyer (avec leur prix), puis des
/// produits jamais scannés trouvés sur Open Food Facts.
class HealthierEquivalents {
  static const int defaultMaxCount = 3;

  static List<HealthierEquivalent> select({
    required String productKey,
    required String? nutriscore,
    CategoryGroup? categoryGroup,
    List<OffEquivalentCandidate> offCandidates = const [],
    Set<String> scannedProductKeys = const {},
    int maxCount = defaultMaxCount,
  }) {
    if (!isPoorNutriscore(nutriscore) || maxCount <= 0) return const [];

    final household = _selectHousehold(
      productKey: productKey,
      nutriscore: nutriscore!,
      categoryGroup: categoryGroup,
      maxCount: maxCount,
    );
    if (household.length >= maxCount) return household;

    final seenKeys = <String>{
      productKey,
      ...scannedProductKeys,
      for (final item in household) item.productKey,
    };

    final offItems = <HealthierEquivalent>[];
    for (final candidate in offCandidates) {
      final barcode = candidate.barcode.trim();
      final name = candidate.name.trim();
      if (barcode.isEmpty || name.isEmpty || name == 'Produit inconnu') continue;
      if (!isBetterNutriscore(candidate.nutriscore, nutriscore)) continue;

      final brand = _cleanBrand(candidate.brand);
      final candidateKey = productKeyFor(barcode: barcode, name: name, brand: brand);
      if (seenKeys.contains(candidateKey) || seenKeys.contains('bc_$barcode')) continue;
      seenKeys
        ..add(candidateKey)
        ..add('bc_$barcode');

      offItems.add(HealthierEquivalent(
        productKey: candidateKey,
        productId: barcode,
        name: name,
        brand: brand,
        nutriscore: candidate.nutriscore!.trim().toLowerCase(),
        imageUrl: _cleanImage(candidate.imageUrl),
        source: EquivalentSource.openFoodFacts,
        barcode: barcode,
        quantity: candidate.quantity,
        unit: candidate.unit,
      ));
    }

    offItems.sort((a, b) => nutriscoreRank(a.nutriscore)!.compareTo(nutriscoreRank(b.nutriscore)!));
    final remaining = maxCount - household.length;
    return [...household, ...offItems.take(remaining)];
  }

  /// Compte les équivalents déjà disponibles localement dans la catégorie du foyer
  static List<HealthierEquivalent> selectHousehold({
    required String productKey,
    required String? nutriscore,
    CategoryGroup? categoryGroup,
    int maxCount = defaultMaxCount,
  }) {
    if (!isPoorNutriscore(nutriscore) || maxCount <= 0) return const [];
    return _selectHousehold(
      productKey: productKey,
      nutriscore: nutriscore!,
      categoryGroup: categoryGroup,
      maxCount: maxCount,
    );
  }

  static List<HealthierEquivalent> _selectHousehold({
    required String productKey,
    required String nutriscore,
    required CategoryGroup? categoryGroup,
    required int maxCount,
  }) {
    if (categoryGroup == null) return const [];

    final matches = [
      for (final product in categoryGroup.products)
        if (product.productKey != productKey && isBetterNutriscore(product.nutriscore, nutriscore)) product,
    ]..sort((a, b) {
        final byScore = nutriscoreRank(a.nutriscore)!.compareTo(nutriscoreRank(b.nutriscore)!);
        if (byScore != 0) return byScore;
        if (a.comparable != b.comparable) return a.comparable ? -1 : 1;
        if (a.comparable && b.comparable) {
          final byUnit = a.unitPrice!.value.compareTo(b.unitPrice!.value);
          if (byUnit != 0) return byUnit;
        }
        return a.best.price.compareTo(b.best.price);
      });

    return [
      for (final product in matches.take(maxCount))
        HealthierEquivalent(
          productKey: product.productKey,
          productId: product.productId,
          name: product.name,
          brand: _cleanBrand(product.brand),
          nutriscore: product.nutriscore!.trim().toLowerCase(),
          imageUrl: _cleanImage(product.imageUrl),
          source: EquivalentSource.household,
          price: product.best.price,
          storeName: product.best.storeName,
          unitPrice: product.best.unitPrice,
          barcode: product.productKey.startsWith('bc_') ? product.productKey.substring(3) : null,
        ),
    ];
  }

  static String? _cleanBrand(String? brand) {
    final trimmed = brand?.trim();
    if (trimmed == null || trimmed.isEmpty || trimmed == 'Marque inconnue') return null;
    return trimmed;
  }

  static String? _cleanImage(String? url) {
    final trimmed = url?.trim();
    if (trimmed == null || !trimmed.startsWith('http') || trimmed.contains('placeholder')) return null;
    return trimmed;
  }
}
