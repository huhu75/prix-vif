// Section « Catégorie » de la fiche produit : les moins chers de la catégorie au kg / L, et sa page
import 'package:flutter/material.dart';

import '../../analytics/analytics.dart';
import '../../models/product_category.dart';
import '../../theme.dart';
import '../category_product_row.dart';

/// Produits de la même catégorie (toutes marques, tous magasins), du moins
/// cher au plus cher au kg / L ; le produit ouvert est mis en évidence.
class CategorySection extends StatelessWidget {
  final ProductCategory? category;
  final CategoryGroup? group;

  /// Clé du produit ouvert (pour le repérer dans la liste)
  final String productKey;

  /// Ouvre le choix de catégorie
  final VoidCallback onChooseCategory;

  /// Ouvre la fiche d'un autre produit de la catégorie
  final void Function(String productId, String productName) onOpenProduct;

  /// Ouvre la page de la catégorie (tous ses produits)
  final VoidCallback onOpenCategory;

  const CategorySection({
    super.key,
    required this.category,
    required this.group,
    required this.productKey,
    required this.onChooseCategory,
    required this.onOpenProduct,
    required this.onOpenCategory,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final group = this.group;
    final others = group?.products.where((p) => p.productKey != productKey).length ?? 0;

    return Column(
      key: const ValueKey('product_category_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Catégorie et bouton pour la changer
        Container(
          decoration: AppTheme.glassmorphism(),
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              const Icon(Icons.category_outlined, color: AppTheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Catégorie', style: theme.textTheme.labelSmall?.copyWith(color: AppTheme.textMuted)),
                    Text(
                      category?.label ?? 'Sans catégorie',
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: category == null ? AppTheme.textSecondary : AppTheme.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              TextButton(
                key: const ValueKey('choose_category'),
                onPressed: onChooseCategory,
                child: Text(category == null ? 'Choisir' : 'Modifier'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (category == null)
          _message(
            context,
            'Choisis une catégorie (par exemple « Jus de pomme ») pour comparer ce produit aux autres marques '
            'et aux autres magasins.',
          )
        else if (group == null || others == 0)
          _message(
            context,
            'C\'est le seul produit de cette catégorie pour l\'instant. Scanne d\'autres marques pour comparer.',
          )
        else ...[
          Text(
            '${group.products.length} produits · ${group.storeCount} magasin${group.storeCount > 1 ? 's' : ''}'
            '${group.unit != null && group.comparableProducts.length >= 2 ? ' · du moins cher au plus cher ${perUnit(group.unit!)}' : ''}',
            style: theme.textTheme.bodySmall?.copyWith(color: AppTheme.textSecondary),
          ),
          const SizedBox(height: 8),
          for (final product in _shown(group)) ...[
            CategoryProductRow(
              product: product,
              cheapest: group.comparableProducts.firstOrNull?.unitPrice,
              isCurrent: product.productKey == productKey,
              onTap: product.productKey == productKey ? null : () => onOpenProduct(product.productId, product.name),
            ),
            const SizedBox(height: 8),
          ],
          OutlinedButton.icon(
            key: const ValueKey('open_category_page'),
            onPressed: onOpenCategory,
            icon: const Icon(Icons.category_outlined),
            label: Text('Voir les ${group.products.length} produits de la catégorie'),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size.fromHeight(46),
              foregroundColor: AppTheme.primary,
              side: BorderSide(color: AppTheme.primary.withValues(alpha: 0.5)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            ),
          ),
        ],
      ],
    );
  }

  /// Les 3 premiers produits, et celui de la fiche s'il est plus loin
  List<CategoryProduct> _shown(CategoryGroup group) {
    final top = group.products.take(_maxShown).toList();
    if (top.any((p) => p.productKey == productKey)) return top;
    final current = group.products.where((p) => p.productKey == productKey);
    return [...top, ...current];
  }

  static const int _maxShown = 3;

  Widget _message(BuildContext context, String text) => Container(
        decoration: AppTheme.glassmorphism(),
        padding: const EdgeInsets.all(14),
        child: Text(text, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: AppTheme.textSecondary)),
      );
}
