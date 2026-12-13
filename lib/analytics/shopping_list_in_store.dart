// Ma liste en magasin (v2.10.0) : ce qu'il reste à prendre, trié pour le
// magasin où l'on est (« Je suis chez X ») ou regroupé par magasin le moins
// cher (« Par magasin »). Les produits cochés passent à la fin.
// Mêmes prix que la synthèse : le dernier prix relevé dans chaque magasin.
import 'shopping_list_analysis.dart';

/// Un produit de la liste face au magasin où l'on est
enum HereStatus {
  /// Le moins cher ici (à un centime près), ou relevé seulement ici
  best,

  /// Prix connu ici, mais moins cher ailleurs
  cheaperElsewhere,

  /// Relevé ailleurs, jamais ici
  notSeenHere,

  /// Aucun prix relevé
  noPrice,
}

/// Ce que vaut un produit de la liste dans le magasin où l'on est
class HereAdvice {
  final HereStatus status;

  /// Dernier prix relevé ici
  final double? priceHere;

  /// Le moins cher ailleurs (pour [HereStatus.cheaperElsewhere] et
  /// [HereStatus.notSeenHere])
  final MapEntry<String, double>? elsewhere;

  /// Relevé aussi dans un autre magasin (« le moins cher » a un sens)
  final bool compared;

  const HereAdvice._(this.status, {this.priceHere, this.elsewhere, this.compared = false});

  /// Écart avec le moins cher ailleurs, pour [HereStatus.cheaperElsewhere]
  double? get saving =>
      status == HereStatus.cheaperElsewhere ? priceHere! - elsewhere!.value : null;

  static const double _cent = 0.01;

  factory HereAdvice.of(ShoppingListEntry entry, String here) {
    final prices = entry.latestPriceByStore;
    if (prices.isEmpty) return const HereAdvice._(HereStatus.noPrice);
    final hereKey = storeKeyIn(prices.keys, here);
    if (hereKey == null) return HereAdvice._(HereStatus.notSeenHere, elsewhere: entry.cheapest);
    final priceHere = prices[hereKey]!;
    final others = prices.entries.where((e) => e.key != hereKey).toList();
    if (others.isEmpty) return HereAdvice._(HereStatus.best, priceHere: priceHere);
    final cheapestOther = others.reduce((a, b) => b.value < a.value ? b : a);
    return priceHere <= cheapestOther.value + _cent
        ? HereAdvice._(HereStatus.best, priceHere: priceHere, compared: true)
        : HereAdvice._(HereStatus.cheaperElsewhere, priceHere: priceHere, elsewhere: cheapestOther, compared: true);
  }
}

/// Le nom de [store] tel qu'il est écrit dans [stores] (sans tenir compte des
/// majuscules ni des espaces autour), `null` s'il n'y est pas
String? storeKeyIn(Iterable<String> stores, String store) {
  final wanted = store.trim().toLowerCase();
  for (final name in stores) {
    if (name.trim().toLowerCase() == wanted) return name;
  }
  return null;
}

/// Nature d'un groupe de Ma liste
enum ListSectionKind {
  /// Liste simple : tout ce qu'il reste à prendre
  toTake,

  /// Par magasin : à prendre là où l'on est (« Je suis chez X »)
  here,

  /// Par magasin : à prendre dans ce magasin, le moins cher pour ces produits
  store,

  /// Par magasin : aucun prix relevé
  noPrice,

  /// Déjà cochés
  checked,
}

/// Un groupe de produits de Ma liste
class ShoppingListSection {
  final ListSectionKind kind;

  /// Magasin du groupe ([ListSectionKind.here] et [ListSectionKind.store])
  final String? store;

  final List<ShoppingListEntry> entries;

  const ShoppingListSection(this.kind, this.entries, {this.store});
}

/// Liste simple : les produits à prendre, puis les cochés. Avec [here], ce qui
/// est le moins cher ici d'abord, puis ce qui a un prix ici mais est moins
/// cher ailleurs, puis ce qui n'y a jamais été relevé, puis sans prix ;
/// l'ordre de la liste est gardé à l'intérieur de chaque groupe.
List<ShoppingListSection> listSections(List<ShoppingListEntry> entries, {String? here}) {
  final toTake = entries.where((e) => !e.item.checked).toList();
  if (here != null) {
    final rank = {
      for (final (index, entry) in toTake.indexed) entry: (HereAdvice.of(entry, here).status.index, index),
    };
    toTake.sort((a, b) {
      final (statusA, indexA) = rank[a]!;
      final (statusB, indexB) = rank[b]!;
      return statusA != statusB ? statusA.compareTo(statusB) : indexA.compareTo(indexB);
    });
  }
  final checked = entries.where((e) => e.item.checked).toList();
  return [
    if (toTake.isNotEmpty) ShoppingListSection(ListSectionKind.toTake, toTake),
    if (checked.isNotEmpty) ShoppingListSection(ListSectionKind.checked, checked),
  ];
}

/// Par magasin : chaque produit à prendre dans le magasin où il est le moins
/// cher (« À prendre chez Leclerc (4) »). Avec [here], ce qui est le moins cher
/// ici forme le premier groupe. Puis les autres magasins (le plus de produits
/// d'abord), les produits sans prix, et enfin les cochés.
List<ShoppingListSection> storeSections(List<ShoppingListEntry> entries, {String? here}) {
  String? hereKey;
  final hereEntries = <ShoppingListEntry>[];
  final byStore = <String, List<ShoppingListEntry>>{};
  final noPrice = <ShoppingListEntry>[];
  for (final entry in entries.where((e) => !e.item.checked)) {
    if (entry.latestPriceByStore.isEmpty) {
      noPrice.add(entry);
    } else if (here != null && HereAdvice.of(entry, here).status == HereStatus.best) {
      hereKey ??= storeKeyIn(entry.latestPriceByStore.keys, here);
      hereEntries.add(entry);
    } else {
      byStore.putIfAbsent(entry.cheapest.key, () => []).add(entry);
    }
  }
  final stores = byStore.entries.toList()
    ..sort((a, b) {
      final bySize = b.value.length.compareTo(a.value.length);
      return bySize != 0 ? bySize : a.key.toLowerCase().compareTo(b.key.toLowerCase());
    });
  final checked = entries.where((e) => e.item.checked).toList();
  return [
    if (hereEntries.isNotEmpty) ShoppingListSection(ListSectionKind.here, hereEntries, store: hereKey ?? here),
    for (final store in stores) ShoppingListSection(ListSectionKind.store, store.value, store: store.key),
    if (noPrice.isNotEmpty) ShoppingListSection(ListSectionKind.noPrice, noPrice),
    if (checked.isNotEmpty) ShoppingListSection(ListSectionKind.checked, checked),
  ];
}
