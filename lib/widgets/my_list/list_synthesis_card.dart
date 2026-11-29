// Synthèse de la liste de courses (v2.5.0) : meilleur magasin unique, barres
// par magasin avec l'écart, panier panaché et son économie, produits sans
// prix connu. Mêmes règles que le panier habituel : aucun prix estimé,
// conclusion à partir de 3 produits comparés.
import 'package:flutter/material.dart';

import '../../analytics/analytics.dart';
import '../../theme.dart';
import '../dashboard/dashboard_card.dart';
import '../dashboard/section_header.dart';

class ListSynthesisCard extends StatelessWidget {
  final ShoppingListAnalysis analysis;

  const ListSynthesisCard({super.key, required this.analysis});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final best = analysis.stores.isEmpty ? null : analysis.bestSingleStore;
    final minTotal = analysis.stores.isEmpty ? 0.0 : analysis.stores.map((s) => s.total).reduce((a, b) => a < b ? a : b);
    final maxTotal = analysis.stores.isEmpty ? 0.0 : analysis.stores.map((s) => s.total).reduce((a, b) => a > b ? a : b);

    return Column(
      key: const ValueKey('list_synthesis_section'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const DashboardSectionHeader(
          icon: Icons.shopping_cart_outlined,
          title: 'Ta liste, où la faire le moins cher ?',
          subtitle: 'Comparée sur les prix relevés dans chaque magasin :',
        ),
        DashboardCard(
          child: analysis.stores.isEmpty
              ? const DashboardEmptyMessage(
                  'Relève un prix pour un produit de ta liste dans un magasin pour comparer.',
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final store in analysis.stores) ...[
                      Row(
                        children: [
                          if (store == best) ...[
                            const Icon(Icons.emoji_events, color: AppTheme.success, size: 18),
                            const SizedBox(width: 6),
                          ],
                          Expanded(
                            child: Text(
                              store.storeName,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: store == best ? AppTheme.success : AppTheme.textPrimary,
                                fontWeight: store == best ? FontWeight.w700 : FontWeight.w500,
                              ),
                            ),
                          ),
                          Flexible(
                            child: Text(
                              store == best
                                  ? formatEuros(store.total)
                                  : '${formatEuros(store.total)} (${formatSignedEuros(store.total - best!.total)})',
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.end,
                              style: theme.textTheme.bodyLarge?.copyWith(
                                color: store == best ? AppTheme.success : AppTheme.textPrimary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      // Plus la barre est longue, plus le magasin est cher
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: maxTotal > minTotal
                              ? 0.35 + 0.65 * (store.total - minTotal) / (maxTotal - minTotal)
                              : 0.35,
                          minHeight: 6,
                          backgroundColor: AppTheme.surfaceLight,
                          valueColor: AlwaysStoppedAnimation(
                            store == best ? AppTheme.success : AppTheme.textMuted,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        store == best
                            ? 'meilleur magasin unique pour ta liste'
                            : '${store.coveredCount} produit${store.coveredCount > 1 ? 's' : ''} sur ${analysis.entries.length}',
                        style: theme.textTheme.labelSmall?.copyWith(color: AppTheme.textMuted),
                      ),
                      const SizedBox(height: 10),
                    ],
                    if (best != null && best.missing.isNotEmpty)
                      Text(
                        'Sans prix connu chez ${best.storeName} : ${best.missing.map((e) => e.item.name).join(', ')}.',
                        key: const ValueKey('list_missing_at_best'),
                        style: theme.textTheme.labelSmall?.copyWith(color: AppTheme.warning),
                      ),
                    if (analysis.isConclusive) ...[
                      const SizedBox(height: 4),
                      Text(
                        'Tout acheter chez ${best!.storeName} : ${formatEuros(analysis.singleTotal)}.',
                        key: const ValueKey('list_single_total'),
                        style: theme.textTheme.bodySmall?.copyWith(color: AppTheme.success, fontWeight: FontWeight.w600),
                      ),
                      if (analysis.savingVsSingleStore > 0.01) ...[
                        const SizedBox(height: 4),
                        Text(
                          'En prenant chaque produit là où il est le moins cher, tu paies '
                          '${formatEuros(analysis.optimalTotal)} et tu économises '
                          '${formatEuros(analysis.savingVsSingleStore)}.',
                          key: const ValueKey('list_optimal_total'),
                          style: theme.textTheme.bodySmall?.copyWith(color: AppTheme.primary, fontWeight: FontWeight.w600),
                        ),
                      ],
                    ] else
                      Text(
                        'Pas encore assez de produits comparés pour conclure : relève au moins '
                        '${ShoppingBasketAnalysis.minCommonProducts} produits de ta liste dans deux magasins.',
                        key: const ValueKey('list_not_conclusive'),
                        style: theme.textTheme.bodySmall?.copyWith(color: AppTheme.warning),
                      ),
                    if (analysis.unknownPrice.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Aucun prix relevé pour : ${analysis.unknownPrice.map((e) => e.item.name).join(', ')}.',
                        key: const ValueKey('list_unknown_price'),
                        style: theme.textTheme.labelSmall?.copyWith(color: AppTheme.textMuted),
                      ),
                    ],
                    const SizedBox(height: 8),
                    Text(
                      'Seuls les prix réellement relevés comptent : aucun prix n\'est estimé.',
                      style: theme.textTheme.labelSmall?.copyWith(color: AppTheme.textMuted),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}
