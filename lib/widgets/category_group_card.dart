// Carte d'une catégorie (onglet Produits, puce Catégories)
import 'package:flutter/material.dart';

import '../analytics/analytics.dart';
import '../theme.dart';
import '../utils/unit_price.dart';
import 'dashboard/dashboard_card.dart';

/// Une catégorie : toutes les marques et tous les magasins, du moins cher au
/// plus cher au kg / L / unité. Un tap sur une offre ouvre la fiche du produit.
class CategoryGroupCard extends StatelessWidget {
  final CategoryGroup group;
  final void Function(String productId, String productName) onProductTap;

  const CategoryGroupCard({super.key, required this.group, required this.onProductTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cheapest = group.cheapest;
    return DashboardCard(
      key: ValueKey('category_${group.category.id}'),
      padding: const EdgeInsets.fromLTRB(14, 12, 6, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            group.category.label,
            style: theme.textTheme.titleSmall?.copyWith(color: AppTheme.textPrimary, fontWeight: FontWeight.w700),
          ),
          Text(
            '${group.productCount} produit${group.productCount > 1 ? 's' : ''} · '
            '${group.storeCount} magasin${group.storeCount > 1 ? 's' : ''}'
            '${group.unit != null ? ' · comparés en ${group.unit!.label}' : ''}',
            style: theme.textTheme.labelSmall?.copyWith(color: AppTheme.textMuted),
          ),
          const SizedBox(height: 6),
          ExpandableList(
            moreLabel: 'autres offres',
            children: [
              for (final offer in group.offers)
                _CategoryOfferRow(
                  offer: offer,
                  comparable: group.isComparable(offer),
                  isCheapest: identical(offer, cheapest),
                  onTap: () => onProductTap(offer.productId, offer.name),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CategoryOfferRow extends StatelessWidget {
  final CategoryOffer offer;
  final bool comparable;
  final bool isCheapest;
  final VoidCallback onTap;

  const _CategoryOfferRow({
    required this.offer,
    required this.comparable,
    required this.isCheapest,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = isCheapest ? AppTheme.success : AppTheme.textPrimary;
    final brand = offer.brand == null || offer.brand!.isEmpty ? '' : ' · ${offer.brand}';
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            SizedBox(
              width: 20,
              child: isCheapest ? const Icon(Icons.emoji_events, color: AppTheme.success, size: 15) : null,
            ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${offer.name}$brand',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(color: color, fontWeight: FontWeight.w600),
                  ),
                  Text(
                    '${offer.storeName} · ${formatEuros(offer.price)}${comparable ? '' : ' · contenance inconnue'}',
                    style: theme.textTheme.bodySmall?.copyWith(color: AppTheme.textSecondary),
                  ),
                ],
              ),
            ),
            Text(
              comparable ? offer.unitPrice!.format() : formatEuros(offer.price),
              style: theme.textTheme.bodyMedium?.copyWith(color: color, fontWeight: FontWeight.w700),
            ),
            const Icon(Icons.chevron_right, color: AppTheme.textMuted, size: 18),
          ],
        ),
      ),
    );
  }
}
