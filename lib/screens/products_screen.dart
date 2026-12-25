// Onglet Produits : une seule liste de tes produits, avec le magasin le moins
// cher, des puces (Tous, Magasins, En hausse, En baisse, Catégories) et la
// recherche en bas de l'écran, sous le pouce
import 'package:flutter/material.dart';

import '../analytics/analytics.dart';
import '../models.dart';
import '../models/product_category.dart';
import '../theme.dart';
import '../utils/product_search.dart';
import '../utils/price_format.dart';
import '../widgets/dashboard/dashboard_card.dart';
import '../widgets/dashboard/empty_dashboard_state.dart';
import '../widgets/dashboard/inflation_card.dart';
import '../widgets/dashboard/stores_tab.dart' show BasketCard;
import '../widgets/magic_title.dart';
import '../widgets/product_thumbnail.dart';
import 'home_screen.dart' show ProductTap, categoryIcon;

/// Puces de l'onglet Produits
enum ProductsFilter { all, stores, increases, decreases, categories }

/// Un produit de la liste : prix par magasin, nombre de prix relevés, image
class _ProductEntry {
  final ProductStorePrices prices;
  final int priceCount;
  final String? imageUrl;
  final DateTime lastDate;
  final ProductCategory? category;

  _ProductEntry({
    required this.prices,
    required this.priceCount,
    required this.imageUrl,
    required this.lastDate,
    required this.category,
  });
}

class ProductsScreen extends StatefulWidget {
  final List<ScanSession> sessions;

  /// Catégorie de chaque produit (clé produit → catégorie)
  final Map<String, ProductCategory> categories;
  final ProductTap onProductTap;

  /// Ouvre la page d'une catégorie (puce « Catégories »)
  final ValueChanged<ProductCategory>? onCategoryTap;

  /// Ouvre la page d'un magasin (puce « Magasins »)
  final ValueChanged<String>? onStoreTap;

  /// Puce choisie à l'ouverture (ex. « En hausse » depuis l'accueil)
  final ProductsFilter initialFilter;

  /// Curseur dans la recherche à l'ouverture (recherche de l'accueil)
  final bool focusSearch;

  /// Recherche déjà remplie (raccourci de catégorie de l'accueil)
  final String initialQuery;

  const ProductsScreen({
    super.key,
    required this.sessions,
    this.categories = const {},
    required this.onProductTap,
    this.onCategoryTap,
    this.onStoreTap,
    this.initialFilter = ProductsFilter.all,
    this.focusSearch = false,
    this.initialQuery = '',
  });

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  // Onglets de la fiche produit
  static const int _evolutionTab = 1;
  static const int _storesTab = 2;

  late final TextEditingController _search = TextEditingController(text: widget.initialQuery);
  final FocusNode _searchFocus = FocusNode();
  late ProductSearchQuery _query = ProductSearchQuery(widget.initialQuery);
  late ProductsFilter _filter = widget.initialFilter;

  @override
  void initState() {
    super.initState();
    if (widget.focusSearch) WidgetsBinding.instance.addPostFrameCallback((_) => _searchFocus.requestFocus());
  }

  @override
  void dispose() {
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _setQuery(String value) => setState(() => _query = ProductSearchQuery(value));

  void _clearQuery() {
    _search.clear();
    _setQuery('');
  }

  /// Tous les produits vus dans un magasin, avec leurs relevés
  List<_ProductEntry> _entries(DashboardStats stats) {
    final groups = groupByProduct(ProductObservation.fromSessions(widget.sessions));
    return [
      for (final prices in stats.productPrices)
        if (groups[prices.productKey] case final observations?)
          _ProductEntry(
            prices: prices,
            priceCount: observations.length,
            imageUrl: productImageUrl(observations),
            lastDate: observations.map((o) => o.date).reduce((a, b) => a.isAfter(b) ? a : b),
            category: stats.categoryOf(prices),
          ),
    ];
  }

  double? _scoreOf(_ProductEntry entry) => _query.score(
        name: entry.prices.name,
        brand: entry.prices.brand,
        categories: [?entry.category?.label],
        stores: entry.prices.storePrices.map((p) => p.storeName),
        barcode: entry.prices.productKey.startsWith('bc_') ? entry.prices.productKey.substring(3) : null,
      );

  /// Produits de la puce Tous : les plus pertinents d'abord en recherche,
  /// sinon les plus récemment relevés
  List<_ProductEntry> _visibleEntries(List<_ProductEntry> entries) {
    if (_query.isEmpty) return [...entries]..sort((a, b) => b.lastDate.compareTo(a.lastDate));
    final scored = [
      for (final entry in entries)
        if (_scoreOf(entry) case final score?) (entry: entry, score: score),
    ]..sort((a, b) {
        final byScore = b.score.compareTo(a.score);
        return byScore != 0 ? byScore : b.entry.lastDate.compareTo(a.entry.lastDate);
      });
    return [for (final s in scored) s.entry];
  }

  bool _changeMatches(PriceChange change) =>
      _query.matches(name: change.name, brand: change.brand, stores: [change.storeName, ?change.cheaperStore]);

  bool _groupMatches(CategoryGroup group) =>
      _query.isEmpty ||
      _query.matches(name: group.category.label) ||
      group.offers.any((o) => _query.matches(name: o.name, brand: o.brand, stores: [o.storeName]));

  bool _storeMatches(StoreCatalog catalog) =>
      _query.isEmpty ||
      _query.matches(name: catalog.storeName) ||
      catalog.products.any((p) => _query.matches(name: p.name, brand: p.product.brand));

  @override
  Widget build(BuildContext context) {
    final appBar = AppBar(title: const NeonTitle(text: 'PRODUITS', fontSize: 20));
    if (widget.sessions.isEmpty) {
      return Scaffold(backgroundColor: AppTheme.backgroundDark, appBar: appBar, body: const EmptyDashboardState());
    }

    final stats = DashboardStats.fromSessions(widget.sessions, categories: widget.categories);
    final entries = _entries(stats);
    final imageByProduct = {for (final e in entries) e.prices.productId: e.imageUrl};
    final increases = stats.increases.where(_changeMatches).toList();
    final decreases = stats.decreases.where(_changeMatches).toList();
    final groups = stats.categoryGroups.where(_groupMatches).toList();
    final stores = StoreCatalog.calculate(widget.sessions).where(_storeMatches).toList();
    final visible = _visibleEntries(entries);
    // « Ton inflation », avec les hausses (pas pendant une recherche) : en tête
    // dès qu'elle dit quelque chose, sinon après la liste
    final inflation = _filter == ProductsFilter.increases && _query.isEmpty
        ? InflationCard(
            inflation: stats.inflation,
            onProductTap: (id, name) => widget.onProductTap(id, name, initialTabIndex: _evolutionTab),
          )
        : null;

    final counts = {
      ProductsFilter.all: visible.length,
      ProductsFilter.stores: stores.length,
      ProductsFilter.increases: increases.length,
      ProductsFilter.decreases: decreases.length,
      ProductsFilter.categories: groups.length,
    };

    return Scaffold(
      backgroundColor: AppTheme.backgroundDark,
      appBar: appBar,
      body: Column(
        children: [
          // Exemples du premier lancement : signalés (v2.12.0)
          if (ScanSession.onlyDemo(widget.sessions)) const _DemoBanner(),
          _FilterChips(selected: _filter, counts: counts, onSelected: (f) => setState(() => _filter = f)),
          Expanded(
            child: switch (_filter) {
              ProductsFilter.all => _list(
                  [
                    for (final entry in visible)
                      _ProductRow(
                        entry: entry,
                        onTap: () =>
                            widget.onProductTap(entry.prices.productId, entry.prices.name, initialTabIndex: _storesTab),
                      ),
                  ],
                  empty: _query.isEmpty
                      ? 'Scanne des produits en magasin : ils apparaîtront ici avec le magasin le moins cher.'
                      : 'Aucun produit ne correspond à « ${_search.text.trim()} ».',
                ),
              ProductsFilter.stores => _list(
                  [
                    for (final catalog in stores)
                      _StoreRow(
                        catalog: catalog,
                        basket: stats.shoppingBasket,
                        onTap: widget.onStoreTap == null ? null : () => widget.onStoreTap!(catalog.storeName),
                      ),
                  ],
                  // Le détail de « Ton panier est moins cher chez … » (pas pendant une recherche)
                  bottom: _query.isEmpty ? BasketCard(analysis: stats.shoppingBasket) : null,
                  header: 'Touche un magasin pour voir tous ses prix',
                  empty: _query.isEmpty
                      ? 'Aucun magasin pour l\'instant : ils arrivent avec tes premiers prix.'
                      : 'Aucun magasin ne correspond à « ${_search.text.trim()} ».',
                ),
              ProductsFilter.increases || ProductsFilter.decreases => _list(
                  [
                    for (final change in _filter == ProductsFilter.increases ? increases : decreases)
                      _ChangeRow(
                        change: change,
                        imageUrl: imageByProduct[change.productId],
                        onTap: () => widget.onProductTap(change.productId, change.name, initialTabIndex: _evolutionTab),
                      ),
                  ],
                  top: stats.inflation.isConclusive ? inflation : null,
                  bottom: stats.inflation.isConclusive ? null : inflation,
                  header: 'Par rapport à ton achat précédent du même produit, dans le même magasin',
                  empty: _filter == ProductsFilter.increases
                      ? 'Aucune hausse depuis tes derniers achats.'
                      : 'Aucune baisse depuis tes derniers achats.',
                ),
              ProductsFilter.categories => _list(
                  [
                    for (final group in groups)
                      _CategoryRow(
                        group: group,
                        onTap: widget.onCategoryTap == null ? null : () => widget.onCategoryTap!(group.category),
                      ),
                  ],
                  header: 'Toutes les marques d\'une catégorie, la moins chère au kg / L en tête',
                  empty: _query.isEmpty
                      ? 'Aucune catégorie pour l\'instant : elles arrivent d\'Open Food Facts au scan, ou se '
                          'choisissent depuis la fiche d\'un produit.'
                      : 'Aucune catégorie ne correspond à « ${_search.text.trim()} ».',
                ),
            },
          ),
        ],
      ),
      // Recherche sous le pouce (au-dessus de la barre du bas et du bouton Scanner)
      bottomNavigationBar: _SearchBar(
        controller: _search,
        focusNode: _searchFocus,
        onChanged: _setQuery,
        onClear: _clearQuery,
      ),
    );
  }

  Widget _list(List<Widget> rows, {required String empty, String? header, Widget? top, Widget? bottom}) {
    return ListView(
      key: ValueKey('products_list_${_filter.name}'),
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
      children: [
        if (top != null) Padding(padding: const EdgeInsets.only(bottom: 16), child: top),
        if (header != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(header, style: const TextStyle(color: AppTheme.textMuted, fontSize: 12)),
          ),
        if (rows.isEmpty)
          Container(
            key: const ValueKey('products_empty'),
            padding: const EdgeInsets.all(18),
            decoration: AppTheme.glassmorphism(),
            child: Text(empty, style: const TextStyle(color: AppTheme.textSecondary, height: 1.4)),
          )
        else
          for (final row in rows) Padding(padding: const EdgeInsets.only(bottom: 10), child: row),
        if (bottom != null) Padding(padding: const EdgeInsets.only(top: 10), child: bottom),
      ],
    );
  }
}

/// Les produits affichés sont les exemples du premier lancement
class _DemoBanner extends StatelessWidget {
  const _DemoBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('products_demo_banner'),
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppTheme.warning.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: AppTheme.warning.withValues(alpha: 0.45)),
      ),
      child: const Row(
        children: [
          Icon(Icons.info_outline, color: AppTheme.warning, size: 18),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Exemples : ils disparaissent dès ton premier prix enregistré',
              style: TextStyle(color: AppTheme.textPrimary, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}

/// Puces Tous · Magasins · En hausse · En baisse · Catégories, avec leur nombre
class _FilterChips extends StatelessWidget {
  final ProductsFilter selected;
  final Map<ProductsFilter, int> counts;
  final ValueChanged<ProductsFilter> onSelected;

  const _FilterChips({required this.selected, required this.counts, required this.onSelected});

  static const _labels = {
    ProductsFilter.all: ('Tous', Icons.local_offer_outlined),
    ProductsFilter.stores: ('Magasins', Icons.storefront_outlined),
    ProductsFilter.increases: ('En hausse', Icons.trending_up),
    ProductsFilter.decreases: ('En baisse', Icons.trending_down),
    ProductsFilter.categories: ('Catégories', Icons.category_outlined),
  };

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 54,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
        children: [
          for (final filter in ProductsFilter.values) ...[
            _chip(filter),
            const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }

  Widget _chip(ProductsFilter filter) {
    final (label, icon) = _labels[filter]!;
    final isSelected = filter == selected;
    final color = switch (filter) {
      ProductsFilter.increases => AppTheme.error,
      ProductsFilter.decreases => AppTheme.success,
      _ => AppTheme.primary,
    };
    return GestureDetector(
      key: ValueKey('products_filter_${filter.name}'),
      onTap: () => onSelected(filter),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          gradient: isSelected
              ? LinearGradient(colors: [color.withValues(alpha: 0.45), color.withValues(alpha: 0.2)])
              : null,
          color: isSelected ? null : AppTheme.surfaceDark,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: isSelected ? color : AppTheme.surfaceLight),
          boxShadow: isSelected ? [BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 10)] : null,
        ),
        child: Row(
          children: [
            Icon(icon, size: 16, color: isSelected ? AppTheme.textPrimary : AppTheme.textSecondary),
            const SizedBox(width: 6),
            Text(
              '$label ${counts[filter] ?? 0}',
              style: TextStyle(
                color: isSelected ? AppTheme.textPrimary : AppTheme.textSecondary,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Une catégorie : son nom, son nombre de produits et le moins cher au kg / L
class _CategoryRow extends StatelessWidget {
  final CategoryGroup group;
  final VoidCallback? onTap;

  const _CategoryRow({required this.group, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final label = group.category.label;
    final count = group.products.length;
    final comparable = group.comparableProducts;
    final best = comparable.isEmpty ? null : comparable.first;
    return _GlassRow(
      rowKey: ValueKey('category_row_${group.category.id}'),
      onTap: onTap,
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                colors: [AppTheme.primary.withValues(alpha: 0.3), AppTheme.secondary.withValues(alpha: 0.18)],
              ),
              border: Border.all(color: AppTheme.primary.withValues(alpha: 0.4)),
            ),
            child: Icon(categoryIcon(label), color: AppTheme.accent, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.w700, fontSize: 15),
                ),
                const SizedBox(height: 2),
                // Le moins cher au kg / L (trophée), sinon la contenance à compléter
                Row(
                  children: [
                    Text(
                      '$count produit${count > 1 ? 's' : ''} · ',
                      style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                    ),
                    if (best != null) ...[
                      const Icon(Icons.emoji_events, color: AppTheme.success, size: 14),
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                      child: Text(
                        best?.name ?? 'contenance à compléter',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: best == null ? AppTheme.textMuted : AppTheme.success, fontSize: 12),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (best != null)
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  best.unitPrice!.format(),
                  style: const TextStyle(color: AppTheme.success, fontWeight: FontWeight.w800, fontSize: 15),
                ),
                Text(
                  '${formatEuros(best.best.price)} · ${best.best.storeName}',
                  style: const TextStyle(color: AppTheme.success, fontSize: 11),
                ),
              ],
            ),
          if (onTap != null) const Icon(Icons.chevron_right, color: AppTheme.textMuted),
        ],
      ),
    );
  }
}

/// Un magasin : ses produits, ceux qui y sont le moins chers et, dès qu'on peut
/// conclure, son écart avec le magasin le moins cher
class _StoreRow extends StatelessWidget {
  final StoreCatalog catalog;
  final ShoppingBasketAnalysis? basket;
  final VoidCallback? onTap;

  const _StoreRow({required this.catalog, required this.basket, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final store = catalog.storeName;
    final count = catalog.products.length;
    final best = catalog.bestCount;
    final basket = this.basket;
    final isCheapest = basket != null && basket.isConclusive && basket.bestStore.storeName == store;
    // Même règle que « Où faire mes courses ? » : au moins 3 produits en commun
    final cost = basket?.stores
        .skip(1)
        .where((s) =>
            s.storeName == store &&
            s.commonWithBest >= ShoppingBasketAnalysis.minCommonProducts &&
            s.extraVsBest > 0.01)
        .firstOrNull;
    return _GlassRow(
      rowKey: ValueKey('store_row_$store'),
      onTap: onTap,
      child: Row(
        children: [
          CircleAvatar(
            radius: 26,
            backgroundColor: (isCheapest ? AppTheme.success : AppTheme.primary).withValues(alpha: 0.2),
            child: Text(
              store.characters.first.toUpperCase(),
              style: TextStyle(
                color: isCheapest ? AppTheme.success : AppTheme.primary,
                fontWeight: FontWeight.w800,
                fontSize: 20,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  store,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.w700, fontSize: 16),
                ),
                const SizedBox(height: 2),
                Text(
                  '$count produit${count > 1 ? 's' : ''}'
                  '${best > 0 ? ' · $best moins cher${best > 1 ? 's' : ''} ici' : ''}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (isCheapest)
            const Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Icon(Icons.emoji_events, color: AppTheme.success, size: 20),
                Text(
                  'le moins cher',
                  style: TextStyle(color: AppTheme.success, fontWeight: FontWeight.w700, fontSize: 12),
                ),
              ],
            )
          else if (cost != null)
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatSignedPercent(cost.percentVsBest),
                  style: const TextStyle(color: AppTheme.warning, fontWeight: FontWeight.w800, fontSize: 16),
                ),
                Text(
                  'que ${basket!.bestStore.storeName}',
                  style: const TextStyle(color: AppTheme.textMuted, fontSize: 12),
                ),
              ],
            ),
          if (onTap != null) const Icon(Icons.chevron_right, color: AppTheme.textMuted),
        ],
      ),
    );
  }
}

/// Une ligne en verre dépoli qui ouvre la fiche du produit
class _GlassRow extends StatelessWidget {
  final Key rowKey;
  final VoidCallback? onTap;
  final Widget child;

  const _GlassRow({required this.rowKey, required this.onTap, required this.child});

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(16);
    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: AppTheme.glassmorphism().copyWith(borderRadius: radius),
        child: InkWell(
          key: rowKey,
          onTap: onTap,
          borderRadius: radius,
          child: Padding(padding: const EdgeInsets.all(12), child: child),
        ),
      ),
    );
  }
}

/// Un produit : photo, nom, nombre de prix relevés, magasin le moins cher
class _ProductRow extends StatelessWidget {
  final _ProductEntry entry;
  final VoidCallback onTap;

  const _ProductRow({required this.entry, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final prices = entry.prices;
    final cheapest = prices.cheapest;
    final compared = prices.hasPriceDifference;
    final stores = prices.storeCount;
    final brand = prices.brand == null || prices.brand!.trim().isEmpty ? '' : '${prices.brand} · ';
    return _GlassRow(
      rowKey: ValueKey('product_row_${prices.productId}'),
      onTap: onTap,
      child: Row(
        children: [
          ProductThumbnail(url: entry.imageUrl),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  prices.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.w700, fontSize: 15),
                ),
                const SizedBox(height: 2),
                Text(
                  '$brand${entry.priceCount} prix · $stores magasin${stores > 1 ? 's' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                formatEuros(cheapest.price),
                style: TextStyle(
                  color: compared ? AppTheme.success : AppTheme.primary,
                  fontWeight: FontWeight.w800,
                  fontSize: 16,
                ),
              ),
              Text(
                compared ? 'chez ${cheapest.storeName}' : cheapest.storeName,
                style: TextStyle(color: compared ? AppTheme.success : AppTheme.textMuted, fontSize: 12),
              ),
              if (cheapest.unitPrice case final unitPrice?)
                Text(
                  unitPrice.format(),
                  key: ValueKey('product_row_unit_price_${prices.productId}'),
                  style: const TextStyle(color: AppTheme.textMuted, fontSize: 11),
                ),
            ],
          ),
          const Icon(Icons.chevron_right, color: AppTheme.textMuted),
        ],
      ),
    );
  }
}

/// Une hausse ou une baisse : prix avant / après dans le même magasin
class _ChangeRow extends StatelessWidget {
  final PriceChange change;
  final String? imageUrl;
  final VoidCallback onTap;

  const _ChangeRow({required this.change, required this.imageUrl, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = change.isIncrease ? AppTheme.error : AppTheme.success;
    return _GlassRow(
      rowKey: ValueKey('change_row_${change.productId}_${change.storeName}'),
      onTap: onTap,
      child: Row(
        children: [
          ProductThumbnail(url: imageUrl),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  change.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.w700, fontSize: 15),
                ),
                const SizedBox(height: 2),
                Text(
                  '${formatEuros(change.latestPrice)} chez ${change.storeName} (avant ${formatEuros(change.previousPrice)})',
                  style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                ),
                if (change.isIncrease && change.cheaperStore != null)
                  Text(
                    'Moins cher chez ${change.cheaperStore} : ${formatEuros(change.cheaperPrice!)}',
                    style: const TextStyle(color: AppTheme.success, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                formatSignedPercent(change.percent),
                style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 16),
              ),
              Text(formatSignedEuros(change.amount), style: TextStyle(color: color, fontSize: 12)),
            ],
          ),
          const Icon(Icons.chevron_right, color: AppTheme.textMuted),
        ],
      ),
    );
  }
}

/// Recherche en bas de l'écran (au-dessus de la barre du bas)
class _SearchBar extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  const _SearchBar({
    required this.controller,
    required this.focusNode,
    required this.onChanged,
    required this.onClear,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      // Marge du bas : le bouton Scanner dépasse de la barre du bas
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 34),
      decoration: BoxDecoration(
        color: AppTheme.backgroundDark,
        border: Border(top: BorderSide(color: Colors.white.withValues(alpha: 0.06))),
      ),
      child: ValueListenableBuilder<TextEditingValue>(
        valueListenable: controller,
        builder: (_, value, _) => TextField(
          key: const ValueKey('products_search'),
          controller: controller,
          focusNode: focusNode,
          onChanged: onChanged,
          textInputAction: TextInputAction.search,
          style: const TextStyle(color: AppTheme.textPrimary),
          decoration: InputDecoration(
            hintText: 'Chercher : produit, marque, magasin',
            prefixIcon: const Icon(Icons.search, color: AppTheme.primary),
            suffixIcon: value.text.isEmpty
                ? null
                : IconButton(icon: const Icon(Icons.close), tooltip: 'Effacer', onPressed: onClear),
            filled: true,
            fillColor: AppTheme.surfaceDark,
            contentPadding: const EdgeInsets.symmetric(vertical: 14),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(26),
              borderSide: BorderSide(color: AppTheme.primary.withValues(alpha: 0.45)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(26),
              borderSide: BorderSide(color: AppTheme.primary.withValues(alpha: 0.45)),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(26),
              borderSide: const BorderSide(color: AppTheme.primary, width: 1.5),
            ),
          ),
        ),
      ),
    );
  }
}
