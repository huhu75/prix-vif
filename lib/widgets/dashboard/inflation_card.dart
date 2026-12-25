// « Ton inflation » (v2.13.0) : l'évolution du panier habituel par magasin.
// Une ligne par magasin, partagée entre l'Accueil et Produits (puce En hausse).
import 'package:flutter/material.dart';

import '../../analytics/analytics.dart';
import '../../theme.dart';
import 'dashboard_card.dart';
import 'section_header.dart';

/// Rouge pour une hausse, vert pour une baisse, gris si rien ne bouge
Color _colorOf({required bool stable, required bool increase}) =>
    stable ? AppTheme.textSecondary : (increase ? AppTheme.error : AppTheme.success);

/// Un magasin : le total des mêmes produits avant et maintenant, et l'écart
class InflationStoreRow extends StatelessWidget {
  final StoreInflation store;
  final VoidCallback? onTap;

  /// Flèche de fin de ligne (ouvrir ou replier le détail)
  final IconData? trailing;

  const InflationStoreRow({super.key, required this.store, this.onTap, this.trailing});

  @override
  Widget build(BuildContext context) {
    final color = _colorOf(stable: store.isStable, increase: store.isIncrease);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(
                store.isStable ? Icons.trending_flat : (store.isIncrease ? Icons.trending_up : Icons.trending_down),
                color: color,
                size: 18,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    store.storeName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.w600),
                  ),
                  Text(
                    'Les ${store.products.length} mêmes produits\n'
                    '${formatEuros(store.totalBefore)} → ${formatEuros(store.totalAfter)}',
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
                  store.isStable ? 'stable' : formatSignedPercent(store.percent),
                  style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 16),
                ),
                Text('en ${store.months} mois', style: const TextStyle(color: AppTheme.textMuted, fontSize: 12)),
              ],
            ),
            if (trailing != null) Icon(trailing, color: AppTheme.textMuted),
          ],
        ),
      ),
    );
  }
}

/// Produits, puce « En hausse » : chaque magasin, avec ses produits d'un tap
class InflationCard extends StatefulWidget {
  final BasketInflation inflation;

  /// Ouvre la fiche d'un produit (sur l'évolution de son prix)
  final void Function(String productId, String productName) onProductTap;

  const InflationCard({super.key, required this.inflation, required this.onProductTap});

  @override
  State<InflationCard> createState() => _InflationCardState();
}

class _InflationCardState extends State<InflationCard> {
  /// Magasin dont les produits sont affichés
  String? _openStore;

  @override
  Widget build(BuildContext context) {
    final inflation = widget.inflation;
    if (!inflation.isConclusive) {
      return const DashboardCard(
        key: ValueKey('inflation_not_conclusive'),
        child: DashboardEmptyMessage(
          'Ton inflation s\'affichera quand ${BasketInflation.minProducts} produits auront été relevés deux fois '
          'dans un même magasin, à un mois d\'écart.',
        ),
      );
    }
    return DashboardCard(
      key: const ValueKey('inflation_card'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const DashboardSectionHeader(
            icon: Icons.show_chart,
            title: 'Ton inflation',
            subtitle: 'Les mêmes produits, dans le même magasin, avant et maintenant',
          ),
          for (final (index, store) in inflation.stores.indexed) ...[
            if (index > 0) Divider(height: 1, color: Colors.white.withValues(alpha: 0.06)),
            InflationStoreRow(
              key: ValueKey('inflation_store_${store.storeName}'),
              store: store,
              trailing: _openStore == store.storeName ? Icons.expand_less : Icons.expand_more,
              onTap: () => setState(() => _openStore = _openStore == store.storeName ? null : store.storeName),
            ),
            if (_openStore == store.storeName)
              Padding(
                padding: const EdgeInsets.only(left: 46, bottom: 8),
                child: ExpandableList(
                  moreLabel: 'autres produits',
                  children: [
                    for (final product in store.products)
                      _InflationProductRow(
                        key: ValueKey('inflation_product_${product.productId}'),
                        product: product,
                        onTap: () => widget.onProductTap(product.productId, product.name),
                      ),
                  ],
                ),
              ),
          ],
          if (inflation.pendingStores.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Pas encore assez de produits relevés deux fois : ${inflation.pendingStores.join(', ')}.',
              key: const ValueKey('inflation_pending'),
              style: const TextStyle(color: AppTheme.textMuted, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }
}

/// Un produit du panier : son prix avant et maintenant dans ce magasin
class _InflationProductRow extends StatelessWidget {
  final InflationProduct product;
  final VoidCallback onTap;

  const _InflationProductRow({super.key, required this.product, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = _colorOf(stable: product.isStable, increase: product.amount > 0);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    product.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: AppTheme.textPrimary, fontSize: 14),
                  ),
                  Text(
                    '${formatEuros(product.before)} → ${formatEuros(product.after)}',
                    style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              product.isStable ? 'même prix' : formatSignedEuros(product.amount),
              style: TextStyle(color: color, fontWeight: FontWeight.w700),
            ),
            const Icon(Icons.chevron_right, color: AppTheme.textMuted, size: 18),
          ],
        ),
      ),
    );
  }
}
