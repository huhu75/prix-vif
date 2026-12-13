// Lignes du comparatif des magasins d'un produit : où aller, où ne pas aller.
// Un prix relevé il y a plus de 2 mois est « ancien » : il reste affiché, à
// vérifier, mais ne sert plus à désigner le moins cher ni le magasin à éviter.
import '../utils/dates.dart';
import '../utils/unit_price.dart';
import 'store_comparison.dart';

/// Âge à partir duquel un prix est ancien (à vérifier)
const int stalePriceDays = 60;

/// Place d'un magasin dans le comparatif
enum StorePriceRole {
  /// Le moins cher (à égalité éventuellement) : y aller
  best,

  /// Le plus cher, avec un vrai écart : à éviter
  avoid,

  /// Entre les deux
  other,

  /// Un seul prix récent : rien à comparer
  alone,

  /// Prix ancien (plus de [stalePriceDays] jours) : à vérifier, hors comparaison
  stale,
}

/// Une ligne du comparatif : un magasin, son prix et sa place
class StorePriceRow {
  final String storeName;
  final double price;

  /// Date du dernier relevé, `null` pour le prix en cours de saisie
  final DateTime? date;

  /// Magasin où l'utilisateur se trouve (celui choisi dans le scanner)
  final bool isCurrentStore;

  /// Écart avec le moins cher des prix récents (0 pour le moins cher et les prix anciens)
  final double diff;
  final StorePriceRole role;

  /// Prix au kg / L / unité, `null` si la contenance est inconnue
  final UnitPrice? unitPrice;

  const StorePriceRow({
    required this.storeName,
    required this.price,
    required this.date,
    required this.isCurrentStore,
    required this.diff,
    required this.role,
    this.unitPrice,
  });

  bool get isTyped => date == null;
  bool get isStale => role == StorePriceRole.stale;
}

/// `true` si [date] date de plus de [stalePriceDays] jours
bool isStalePrice(DateTime date, [DateTime? now]) => daysAgo(date, now) > stalePriceDays;

/// Lignes du comparatif : d'abord les prix récents du moins cher au plus cher,
/// puis les prix anciens. Le dernier prix de [currentStore] est remplacé par
/// [typedPrice] s'il est saisi (un prix saisi est toujours récent). Le prix au
/// kg / L de chaque ligne vient du relevé, sinon de la contenance [size] (par
/// défaut celle du produit).
List<StorePriceRow> buildStorePriceRows(
  ProductStorePrices prices, {
  String? currentStore,
  double? typedPrice,
  PackageSize? size,
  DateTime? now,
}) {
  final packageSize = size ?? prices.size;
  UnitPrice? unitPriceFor(double price, UnitPrice? known) =>
      known ?? (packageSize == null || price <= 0 ? null : UnitPrice(price / packageSize.amount, packageSize.unit));
  final entries = <_Entry>[
    for (final p in prices.storePrices)
      if (!(typedPrice != null && p.storeName == currentStore))
        (store: p.storeName, price: p.price, date: p.date, unitPrice: unitPriceFor(p.price, p.unitPrice)),
    if (typedPrice != null && currentStore != null)
      (store: currentStore, price: typedPrice, date: null, unitPrice: unitPriceFor(typedPrice, null)),
  ];
  bool stale(_Entry e) => e.date != null && isStalePrice(e.date!, now);
  final fresh = entries.where((e) => !stale(e)).toList()..sort((a, b) => a.price.compareTo(b.price));
  final old = entries.where(stale).toList()..sort((a, b) => a.price.compareTo(b.price));

  final rows = <StorePriceRow>[];
  if (fresh.isNotEmpty) {
    final cheapest = fresh.first.price;
    final highest = fresh.last.price;
    final compared = fresh.length >= 2 && highest - cheapest > 0.009;
    for (final e in fresh) {
      rows.add(StorePriceRow(
        storeName: e.store,
        price: e.price,
        date: e.date,
        isCurrentStore: e.store == currentStore,
        diff: e.price - cheapest,
        unitPrice: e.unitPrice,
        role: fresh.length == 1
            ? StorePriceRole.alone
            : !compared || e.price - cheapest <= 0.009
                ? StorePriceRole.best
                : highest - e.price <= 0.009
                    ? StorePriceRole.avoid
                    : StorePriceRole.other,
      ));
    }
  }
  for (final e in old) {
    rows.add(StorePriceRow(
      storeName: e.store,
      price: e.price,
      date: e.date,
      isCurrentStore: e.store == currentStore,
      diff: 0,
      role: StorePriceRole.stale,
      unitPrice: e.unitPrice,
    ));
  }
  return rows;
}

typedef _Entry = ({String store, double price, DateTime? date, UnitPrice? unitPrice});
