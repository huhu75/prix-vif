// Une ligne de produit dans la page d'un magasin : son prix ici, et le prix
// de l'autre magasin le moins cher
import 'package:flutter/material.dart';

import '../analytics/analytics.dart';
import '../theme.dart';
import '../utils/dates.dart';
import '../utils/price_format.dart';
import 'product_thumbnail.dart';

class StoreProductRow extends StatelessWidget {
  final StoreProduct product;
  final VoidCallback? onTap;

  const StoreProductRow({super.key, required this.product, this.onTap});

  @override
  Widget build(BuildContext context) {
    final here = product.here;
    final elsewhere = product.elsewhere;
    final brand = product.product.brand?.trim() ?? '';
    final color = switch (product.status) {
      StoreProductStatus.best => AppTheme.success,
      StoreProductStatus.cheaperElsewhere => AppTheme.warning,
      StoreProductStatus.onlyHere => AppTheme.textPrimary,
      StoreProductStatus.stale => AppTheme.textMuted,
    };
    // Ce que vaut ce prix : l'autre magasin le moins cher et son prix
    final comparison = elsewhere == null
        ? null
        : product.gap.abs() <= 0.009
            ? 'Même prix chez ${elsewhere.storeName}'
            : '${formatEuros(elsewhere.price)} chez ${elsewhere.storeName}';
    final radius = BorderRadius.circular(16);

    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: AppTheme.glassmorphism().copyWith(borderRadius: radius),
        child: InkWell(
          key: ValueKey('store_product_${product.product.productKey}'),
          onTap: onTap,
          borderRadius: radius,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                ProductThumbnail(url: product.imageUrl),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppTheme.textPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 15,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [if (here.date case final date?) formatAge(date), if (brand.isNotEmpty) brand].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: AppTheme.textMuted, fontSize: 12),
                      ),
                      if (comparison != null)
                        Text(
                          comparison,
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
                      formatEuros(here.price),
                      style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 16),
                    ),
                    if (product.status == StoreProductStatus.cheaperElsewhere)
                      Text(
                        '${formatSignedEuros(product.gap)} ici',
                        style: const TextStyle(color: AppTheme.warning, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    if (here.unitPrice case final unitPrice?)
                      Text(unitPrice.format(), style: const TextStyle(color: AppTheme.textMuted, fontSize: 11)),
                  ],
                ),
                if (onTap != null) const Icon(Icons.chevron_right, color: AppTheme.textMuted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
