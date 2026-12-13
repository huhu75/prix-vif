// Page Catégorie : tous les produits d'une catégorie, le moins cher au kg / L en tête
import 'package:flutter/material.dart';

import '../analytics/analytics.dart';
import '../services/scan_repository.dart';
import '../theme.dart';
import '../utils/unit_price.dart';
import '../widgets/category_product_row.dart';
import '../widgets/magic_title.dart';
import '../widgets/nav_buttons.dart';
import 'home_screen.dart' show categoryIcon;
import 'product_detail_screen.dart';

/// Tous les produits relevés d'une catégorie (toutes marques, tous magasins),
/// chacun avec sa meilleure offre : d'abord ceux dont la contenance est
/// connue, du moins cher au plus cher au kg / L, puis les autres par prix.
class CategoryScreen extends StatefulWidget {
  final ScanRepository repository;
  final String categoryId;

  /// Nom affiché avant le chargement (et si la catégorie n'a plus de produit)
  final String categoryLabel;

  /// Données modifiées depuis la fiche d'un produit (prix, contenance…)
  final Future<void> Function()? onChanged;

  const CategoryScreen({
    super.key,
    required this.repository,
    required this.categoryId,
    required this.categoryLabel,
    this.onChanged,
  });

  @override
  State<CategoryScreen> createState() => _CategoryScreenState();
}

class _CategoryScreenState extends State<CategoryScreen> {
  CategoryGroup? _group;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final sessions = await widget.repository.getAllScans();
    final group = CategoryGroup.forCategory(widget.categoryId, sessions, widget.repository.getAllProductCategories());
    if (!mounted) return;
    setState(() {
      _group = group;
      _loaded = true;
    });
  }

  Future<void> _openProduct(CategoryProduct product) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ProductDetailScreen(
        repository: widget.repository,
        productId: product.productId,
        productName: product.name,
        onChanged: widget.onChanged,
      ),
    ));
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final group = _group;
    final label = group?.category.label ?? widget.categoryLabel;
    final comparable = group?.comparableProducts ?? const <CategoryProduct>[];
    final others = group?.products.where((p) => !p.comparable).toList() ?? const <CategoryProduct>[];
    final cheapest = comparable.isEmpty ? null : comparable.first.unitPrice;
    final unit = switch (group?.unit) {
      PriceUnit.kilogram => 'au kg',
      PriceUnit.liter => 'au litre',
      PriceUnit.piece => 'à l\'unité',
      null => null,
    };

    return Scaffold(
      backgroundColor: AppTheme.backgroundDark,
      appBar: AppBar(
        leading: const AppBackButton(),
        title: NeonTitle(text: label.toUpperCase(), fontSize: 18),
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              key: const ValueKey('category_page'),
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              children: [
                // La catégorie en une ligne
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: AppTheme.glassmorphism(),
                  child: Row(
                    children: [
                      Container(
                        width: 48,
                        height: 48,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: LinearGradient(
                            colors: [
                              AppTheme.primary.withValues(alpha: 0.3),
                              AppTheme.secondary.withValues(alpha: 0.18),
                            ],
                          ),
                          border: Border.all(color: AppTheme.primary.withValues(alpha: 0.4)),
                        ),
                        child: Icon(categoryIcon(label), color: AppTheme.accent, size: 24),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          group == null
                              ? 'Aucun produit relevé dans cette catégorie pour l\'instant.'
                              : '${group.products.length} produit${group.products.length > 1 ? 's' : ''} · '
                                    '${group.storeCount} magasin${group.storeCount > 1 ? 's' : ''}'
                                    '${unit != null && comparable.length >= 2 ? '\nDu moins cher au plus cher $unit' : ''}',
                          key: const ValueKey('category_summary'),
                          style: const TextStyle(color: AppTheme.textSecondary, height: 1.35),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                for (final product in comparable) ...[
                  CategoryProductRow(product: product, cheapest: cheapest, onTap: () => _openProduct(product)),
                  const SizedBox(height: 8),
                ],

                // Produits sans contenance : leur prix seulement
                if (others.isNotEmpty) ...[
                  Padding(
                    padding: EdgeInsets.only(top: comparable.isEmpty ? 0 : 10, bottom: 8),
                    child: Text(
                      comparable.isEmpty
                          ? 'Contenance inconnue : ajoute-la sur la fiche d\'un produit pour comparer au kg / L.'
                          : 'Sans contenance : ajoute-la sur leur fiche pour les classer.',
                      key: const ValueKey('category_without_contents'),
                      style: const TextStyle(color: AppTheme.textMuted, fontSize: 12),
                    ),
                  ),
                  for (final product in others) ...[
                    CategoryProductRow(product: product, cheapest: cheapest, onTap: () => _openProduct(product)),
                    const SizedBox(height: 8),
                  ],
                ],
              ],
            ),
    );
  }
}
