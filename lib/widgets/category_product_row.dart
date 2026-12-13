// Une ligne de produit d'une catégorie : photo, nom, Nutri-Score, meilleur prix et prix au kg / L
import 'package:flutter/material.dart';

import '../analytics/analytics.dart';
import '../theme.dart';
import '../utils/price_format.dart';
import '../utils/unit_price.dart';
import 'price_card.dart' show NutriScoreBadge;

/// Un produit de la catégorie avec sa meilleure offre. Le moins cher au kg / L
/// porte un trophée vert ; les autres affichent leur écart avec lui ; un
/// produit sans contenance connue affiche son prix et « contenance ? ».
class CategoryProductRow extends StatelessWidget {
  final CategoryProduct product;

  /// Prix au kg / L du moins cher de la catégorie (pour l'écart en %)
  final UnitPrice? cheapest;

  /// Produit de la fiche ouverte
  final bool isCurrent;
  final VoidCallback? onTap;

  const CategoryProductRow({
    super.key,
    required this.product,
    required this.cheapest,
    this.isCurrent = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final best = product.best;
    final unitPrice = product.unitPrice;
    final cheapest = this.cheapest;
    final isCheapest = unitPrice != null && cheapest != null && (unitPrice.value - cheapest.value).abs() < 0.005;
    final gap = unitPrice == null || cheapest == null || cheapest.value <= 0 || isCheapest
        ? null
        : (unitPrice.value / cheapest.value - 1) * 100;
    final accent = isCheapest ? AppTheme.success : AppTheme.textPrimary;
    final brand = product.brand;
    final hasBrand = brand != null && brand.trim().isNotEmpty && brand != 'Marque inconnue';
    final stores = product.storeCount;
    final image = product.imageUrl;

    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          color: isCheapest ? AppTheme.success.withValues(alpha: 0.1) : AppTheme.surfaceDark,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isCurrent
                ? AppTheme.primary
                : isCheapest
                ? AppTheme.success.withValues(alpha: 0.7)
                : AppTheme.surfaceLight,
            width: isCurrent || isCheapest ? 1.5 : 1,
          ),
        ),
        child: InkWell(
          key: ValueKey('category_product_${product.productKey}'),
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: image != null ? 0.95 : 0.06),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: image != null
                      ? Image.network(
                          image,
                          fit: BoxFit.contain,
                          errorBuilder: (_, _, _) => const Icon(Icons.shopping_bag_outlined, color: AppTheme.textMuted),
                        )
                      : const Icon(Icons.shopping_bag_outlined, color: AppTheme.textMuted),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (isCheapest) ...[
                            const Padding(
                              padding: EdgeInsets.only(top: 1),
                              child: Icon(Icons.emoji_events, color: AppTheme.success, size: 16),
                            ),
                            const SizedBox(width: 4),
                          ],
                          Flexible(
                            child: Text(
                              product.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: accent, fontWeight: FontWeight.w700, fontSize: 14, height: 1.2),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      // Où l'acheter d'abord : une marque longue ne doit pas le cacher
                      Text(
                        [
                          '${formatEuros(best.price)} chez ${best.storeName}',
                          if (stores > 1) '$stores magasins',
                          if (isCurrent) 'ce produit',
                          if (hasBrand) brand,
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: isCurrent ? AppTheme.primary : AppTheme.textSecondary, fontSize: 12),
                      ),
                      if (product.nutriscore != null) ...[
                        const SizedBox(height: 4),
                        NutriScoreBadge(score: product.nutriscore!),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      unitPrice?.format() ?? formatEuros(best.price),
                      style: TextStyle(color: accent, fontWeight: FontWeight.w800, fontSize: 15),
                    ),
                    Text(
                      isCheapest
                          ? 'le moins cher'
                          : gap != null
                          ? '${formatSignedPercent(gap)} ${perUnit(unitPrice!.unit)}'
                          : unitPrice == null
                          ? 'contenance ?'
                          : '',
                      style: TextStyle(
                        color: isCheapest
                            ? AppTheme.success
                            : gap != null
                            ? AppTheme.warning
                            : AppTheme.textMuted,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                if (onTap != null) const Icon(Icons.chevron_right, color: AppTheme.textMuted, size: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// « au kg », « au L », « à l'unité »
String perUnit(PriceUnit unit) => switch (unit) {
      PriceUnit.kilogram => 'au kg',
      PriceUnit.liter => 'au L',
      PriceUnit.piece => 'à l\'unité',
    };
