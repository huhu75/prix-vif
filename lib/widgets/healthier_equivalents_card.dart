// « Mieux choisir » : jusqu'à 3 équivalents mieux notés au Nutri-Score
// (d'abord ceux du foyer avec leur prix, puis Open Food Facts avec + Ma liste)
import 'package:flutter/material.dart';

import '../analytics/analytics.dart';
import '../theme.dart';
import '../utils/price_format.dart';
import '../utils/unit_price.dart';
import 'price_card.dart' show NutriScoreBadge;

/// Section complète pour la fiche produit : jusqu'à 3 équivalents mieux notés
class HealthierEquivalentsSection extends StatelessWidget {
  final List<HealthierEquivalent> equivalents;
  final bool isLoading;
  final bool networkError;
  final bool hasCategory;
  final double? Function(String productKey) listQuantityOf;
  final void Function(HealthierEquivalent equivalent) onOpenHouseholdProduct;
  final void Function(HealthierEquivalent equivalent) onAddToList;

  const HealthierEquivalentsSection({
    super.key,
    required this.equivalents,
    required this.isLoading,
    required this.networkError,
    required this.hasCategory,
    required this.listQuantityOf,
    required this.onOpenHouseholdProduct,
    required this.onAddToList,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      key: const ValueKey('product_healthier_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!hasCategory)
          _InfoMessage(
            icon: Icons.category_outlined,
            text: 'Choisis une catégorie pour découvrir des équivalents mieux notés.',
          )
        else ...[
          for (final eq in equivalents) ...[
            _FullEquivalentRow(
              equivalent: eq,
              listQuantity: listQuantityOf(eq.productKey),
              onTap: eq.isHousehold ? () => onOpenHouseholdProduct(eq) : null,
              onAddToList: () => onAddToList(eq),
            ),
            const SizedBox(height: 8),
          ],
          if (isLoading)
            Container(
              key: const ValueKey('healthier_loading'),
              padding: const EdgeInsets.all(14),
              decoration: AppTheme.glassmorphism(),
              child: const Row(
                children: [
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.success),
                  ),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Recherche d\'équivalents mieux notés sur Open Food Facts...',
                      style: TextStyle(color: AppTheme.textSecondary, fontSize: 13),
                    ),
                  ),
                ],
              ),
            )
          else if (equivalents.isEmpty)
            _InfoMessage(
              icon: networkError ? Icons.wifi_off_outlined : Icons.eco_outlined,
              text: networkError
                  ? 'Connexion requise pour voir d\'autres équivalents sur Open Food Facts.'
                  : 'Aucun équivalent mieux noté trouvé dans cette catégorie.',
            )
          else if (networkError && equivalents.length < HealthierEquivalents.defaultMaxCount)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                'Connecte-toi pour compléter avec des produits Open Food Facts.',
                key: const ValueKey('healthier_offline_note'),
                style: theme.textTheme.bodySmall?.copyWith(color: AppTheme.textMuted),
              ),
            ),
        ],
      ],
    );
  }
}

/// Version courte pour le Résultat du scan en rayon
class HealthierEquivalentsCompactCard extends StatelessWidget {
  final String currentNutriscore;
  final List<HealthierEquivalent> equivalents;
  final bool isLoading;
  final double? Function(String productKey) listQuantityOf;
  final void Function(HealthierEquivalent equivalent) onAddToList;

  const HealthierEquivalentsCompactCard({
    super.key,
    required this.currentNutriscore,
    required this.equivalents,
    required this.isLoading,
    required this.listQuantityOf,
    required this.onAddToList,
  });

  @override
  Widget build(BuildContext context) {
    if (equivalents.isEmpty && !isLoading) return const SizedBox.shrink();
    final theme = Theme.of(context);

    return Container(
      key: const ValueKey('scan_result_healthier_equivalents'),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
      decoration: AppTheme.glassmorphism().copyWith(
        border: Border.all(color: AppTheme.success.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.eco_outlined, color: AppTheme.success, size: 18),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Mieux choisir',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: AppTheme.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Text(
                'Mieux que ${currentNutriscore.trim().toUpperCase()}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: AppTheme.success,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < equivalents.length; i++) ...[
            if (i > 0) Divider(height: 12, color: Colors.white.withValues(alpha: 0.06)),
            _CompactEquivalentRow(
              equivalent: equivalents[i],
              listQuantity: listQuantityOf(equivalents[i].productKey),
              onAddToList: () => onAddToList(equivalents[i]),
            ),
          ],
          if (isLoading) ...[
            if (equivalents.isNotEmpty) const SizedBox(height: 8),
            const Row(
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2, color: AppTheme.success),
                ),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Recherche d\'équivalents mieux notés...',
                    style: TextStyle(color: AppTheme.textMuted, fontSize: 12),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _FullEquivalentRow extends StatelessWidget {
  final HealthierEquivalent equivalent;
  final double? listQuantity;
  final VoidCallback? onTap;
  final VoidCallback onAddToList;

  const _FullEquivalentRow({
    required this.equivalent,
    required this.listQuantity,
    required this.onTap,
    required this.onAddToList,
  });

  @override
  Widget build(BuildContext context) {
    final eq = equivalent;
    final image = eq.imageUrl;
    final hasImage = image != null && image.startsWith('http');

    return Material(
      color: Colors.transparent,
      child: Ink(
        decoration: BoxDecoration(
          color: eq.isHousehold ? AppTheme.success.withValues(alpha: 0.08) : AppTheme.surfaceDark,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: eq.isHousehold ? AppTheme.success.withValues(alpha: 0.45) : AppTheme.surfaceLight,
          ),
        ),
        child: InkWell(
          key: ValueKey('healthier_eq_${eq.productKey}'),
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
                    color: Colors.white.withValues(alpha: hasImage ? 0.95 : 0.06),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: hasImage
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
                      Text(
                        eq.name,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppTheme.textPrimary,
                          fontWeight: FontWeight.w700,
                          fontSize: 14,
                          height: 1.2,
                        ),
                      ),
                      if (eq.brand != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          eq.brand!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
                        ),
                      ],
                      const SizedBox(height: 5),
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          NutriScoreBadge(score: eq.nutriscore),
                          if (eq.isHousehold && eq.price != null && eq.storeName != null)
                            Text(
                              [
                                '${formatEuros(eq.price!)} chez ${eq.storeName}',
                                if (eq.unitPrice != null) eq.unitPrice!.format(),
                              ].join(' · '),
                              style: const TextStyle(
                                color: AppTheme.success,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            )
                          else
                            const Text(
                              'Prix pas encore relevé',
                              style: TextStyle(color: AppTheme.textMuted, fontSize: 12, fontWeight: FontWeight.w600),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                if (eq.isHousehold)
                  const Icon(Icons.chevron_right, color: AppTheme.textMuted, size: 20)
                else
                  _AddListChip(
                    key: ValueKey('healthier_eq_add_${eq.productKey}'),
                    quantity: listQuantity,
                    onTap: onAddToList,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CompactEquivalentRow extends StatelessWidget {
  final HealthierEquivalent equivalent;
  final double? listQuantity;
  final VoidCallback onAddToList;

  const _CompactEquivalentRow({
    required this.equivalent,
    required this.listQuantity,
    required this.onAddToList,
  });

  @override
  Widget build(BuildContext context) {
    final eq = equivalent;
    return Row(
      key: ValueKey('scan_healthier_eq_${eq.productKey}'),
      children: [
        NutriScoreBadge(score: eq.nutriscore),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                eq.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.w600, fontSize: 13),
              ),
              Text(
                eq.isHousehold && eq.price != null && eq.storeName != null
                    ? [
                        '${formatEuros(eq.price!)} chez ${eq.storeName}',
                        if (eq.unitPrice != null) eq.unitPrice!.format(),
                      ].join(' · ')
                    : 'Prix pas encore relevé',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: eq.isHousehold ? AppTheme.success : AppTheme.textMuted,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        if (!eq.isHousehold) ...[
          const SizedBox(width: 6),
          _AddListChip(
            key: ValueKey('scan_healthier_add_${eq.productKey}'),
            quantity: listQuantity,
            onTap: onAddToList,
          ),
        ],
      ],
    );
  }
}

class _AddListChip extends StatelessWidget {
  final double? quantity;
  final VoidCallback onTap;

  const _AddListChip({super.key, required this.quantity, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final added = quantity != null;
    final color = added ? AppTheme.success : AppTheme.primary;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: color.withValues(alpha: 0.5)),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(added ? Icons.check : Icons.playlist_add, color: color, size: 15),
              const SizedBox(width: 4),
              Text(
                added ? 'Liste ×${formatAmount(quantity!)}' : '+ Ma liste',
                style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InfoMessage extends StatelessWidget {
  final IconData icon;
  final String text;

  const _InfoMessage({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: AppTheme.glassmorphism(),
      child: Row(
        children: [
          Icon(icon, color: AppTheme.textMuted, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppTheme.textSecondary),
            ),
          ),
        ],
      ),
    );
  }
}
