import '../models.dart';
import '../utils/unit_price.dart';

// ===================================================
// Briques communes aux calculs d'analyse des prix
// ===================================================

/// Clé d'identité d'un produit : EAN si connu, sinon nom + marque normalisés.
String productKeyOf(ScannedItem item) => productKeyFor(barcode: item.barcode, name: item.name, brand: item.brand);

/// Clé d'identité d'un produit à partir de ses champs (voir [productKeyOf])
String productKeyFor({String? barcode, required String name, String? brand}) {
  final ean = barcode?.trim();
  if (ean != null && ean.isNotEmpty) return 'bc_$ean';
  return 'name_${name.trim().toLowerCase()}_${(brand ?? '').trim().toLowerCase()}';
}

/// Identifiant à passer à la fiche produit : EAN, sinon nom, sinon id.
String productIdOf(ScannedItem item) {
  final barcode = item.barcode?.trim();
  if (barcode != null && barcode.isNotEmpty) return barcode;
  final name = item.name.trim();
  return name.isNotEmpty ? name : item.id;
}

/// Magasin d'un article : celui de l'article, sinon celui de sa session.
String? resolveStoreName(ScannedItem item, ScanSession session) {
  final raw = (item.storeName ?? session.storeName ?? '').trim();
  return raw.isEmpty ? null : raw;
}

/// Un article scanné avec son identité produit et son magasin résolus.
class ProductObservation {
  final ScannedItem item;
  final String key;
  final String productId;
  final String? storeName;

  /// Prix au kg / L / unité, `null` si la contenance est inconnue
  final UnitPrice? unitPrice;

  ProductObservation(this.item, ScanSession session)
      : key = productKeyOf(item),
        productId = productIdOf(item),
        storeName = resolveStoreName(item, session),
        unitPrice = item.unitPrice;

  double get price => item.price;
  DateTime get date => item.scanDate;

  /// Prix d'un seul article : une ligne de ticket « 2 × Lait » (« 2 unité » ou
  /// « 2 » « x 1 L ») porte le prix des deux
  double get pricePerArticle => price / _articleCount(item);

  /// Toutes les observations d'une liste de sessions, dans l'ordre des sessions.
  static List<ProductObservation> fromSessions(List<ScanSession> sessions) => [
        for (final session in sessions)
          for (final item in session.items) ProductObservation(item, session),
      ];
}

/// Ligne sans contenance : rien, ou un nombre d'articles (« 2 unité » d'un ticket)
bool _isCountOnly(ScannedItem item) {
  final unit = item.unit?.trim().toLowerCase() ?? '';
  return unit.isEmpty || unit == 'unité';
}

/// Nombre d'articles d'un relevé : 1, sauf une ligne de ticket qui en compte
/// plusieurs (voir `ticketLineQuantity`)
double _articleCount(ScannedItem item) {
  final unit = item.unit?.trim().toLowerCase() ?? '';
  final count = item.quantity ?? 1;
  final isTicketCount = unit == 'unité' || RegExp(r'^x\s*\d').hasMatch(unit);
  return isTicketCount && count > 1 ? count : 1;
}

/// Contenance d'un article du produit (la plus récente lisible), hors lots de
/// ticket (« x 250 g ») et lignes comptées à l'unité : sert à calculer le prix
/// au kg / L des relevés enregistrés sans contenance. `null` si inconnue.
PackageSize? productPackageSize(Iterable<ProductObservation> observations) {
  final contents = productContents(observations);
  return contents == null ? null : parsePackageSize(contents.quantity, contents.unit);
}

/// La même contenance que [productPackageSize], telle qu'elle est écrite sur
/// l'article (« 500 » « g », ou `null` « 6 x 1,5 L ») : sert à la reporter sur
/// une ligne de ticket (v2.11.0). `null` si inconnue.
({double? quantity, String unit})? productContents(Iterable<ProductObservation> observations) {
  final sorted = [...observations]..sort((a, b) => b.date.compareTo(a.date));
  for (final o in sorted) {
    if (_isCountOnly(o.item) || o.item.unit!.trim().toLowerCase().startsWith('x')) continue;
    final size = parsePackageSize(o.item.quantity, o.item.unit);
    if (size != null && size.amount > 0) return (quantity: o.item.quantity, unit: o.item.unit!.trim());
  }
  return null;
}

/// Prix au kg / L / unité d'un relevé : le sien s'il a une contenance, sinon
/// avec la contenance [size] du produit (multipliée par le nombre d'articles
/// d'une ligne de ticket)
UnitPrice? unitPriceOf(ProductObservation observation, PackageSize? size) {
  final countOnly = _isCountOnly(observation.item);
  if (size == null || observation.price <= 0 || (!countOnly && observation.unitPrice != null)) {
    return observation.unitPrice;
  }
  final count = countOnly ? (observation.item.quantity ?? 1) : 1.0;
  if (count <= 0) return observation.unitPrice;
  return UnitPrice(observation.price / (count * size.amount), size.unit);
}

/// Regroupe les observations par produit, en conservant l'ordre de première apparition.
Map<String, List<ProductObservation>> groupByProduct(Iterable<ProductObservation> observations) {
  final groups = <String, List<ProductObservation>>{};
  for (final observation in observations) {
    groups.putIfAbsent(observation.key, () => []).add(observation);
  }
  return groups;
}

/// Dernière observation de chaque magasin (les observations sans magasin sont ignorées).
Map<String, ProductObservation> latestByStore(Iterable<ProductObservation> observations) {
  final latest = <String, ProductObservation>{};
  for (final observation in observations) {
    final store = observation.storeName;
    if (store == null) continue;
    final existing = latest[store];
    if (existing == null || observation.date.isAfter(existing.date)) {
      latest[store] = observation;
    }
  }
  return latest;
}
