// Page d'un magasin : tous les produits relevés là, d'abord ceux à y prendre
import 'package:flutter/material.dart';

import '../analytics/analytics.dart';
import '../services/scan_repository.dart';
import '../theme.dart';
import '../widgets/magic_title.dart';
import '../widgets/nav_buttons.dart';
import '../widgets/store_product_row.dart';
import 'product_detail_screen.dart';

/// Tous les prix relevés dans un magasin, rangés selon ce qu'ils valent : les
/// moins chers ici, ceux qui sont moins chers ailleurs, ceux qui n'ont été vus
/// qu'ici, puis les prix trop anciens. Un tap ouvre la fiche du produit.
class StoreProductsScreen extends StatefulWidget {
  final ScanRepository repository;
  final String storeName;

  /// Données modifiées depuis la fiche d'un produit (prix, magasin…)
  final Future<void> Function()? onChanged;

  const StoreProductsScreen({super.key, required this.repository, required this.storeName, this.onChanged});

  @override
  State<StoreProductsScreen> createState() => _StoreProductsScreenState();
}

class _StoreProductsScreenState extends State<StoreProductsScreen> {
  StoreCatalog? _catalog;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final sessions = await widget.repository.getAllScans();
    final catalog = StoreCatalog.forStore(sessions, widget.storeName);
    if (!mounted) return;
    setState(() {
      _catalog = catalog;
      _loaded = true;
    });
  }

  Future<void> _openProduct(StoreProduct product) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ProductDetailScreen(
        repository: widget.repository,
        productId: product.product.productId,
        productName: product.name,
        onChanged: widget.onChanged,
      ),
    ));
    if (mounted) await _load();
  }

  static (String, IconData, Color) _section(StoreProductStatus status) => switch (status) {
        StoreProductStatus.best => ('Le moins cher ici', Icons.emoji_events, AppTheme.success),
        StoreProductStatus.cheaperElsewhere => ('Moins cher ailleurs', Icons.trending_down, AppTheme.warning),
        StoreProductStatus.onlyHere => ('Pas encore comparé', Icons.storefront_outlined, AppTheme.textSecondary),
        StoreProductStatus.stale => ('Prix ancien, à vérifier', Icons.history, AppTheme.textMuted),
      };

  @override
  Widget build(BuildContext context) {
    final catalog = _catalog;
    return Scaffold(
      backgroundColor: AppTheme.backgroundDark,
      appBar: AppBar(
        leading: const AppBackButton(),
        title: NeonTitle(text: widget.storeName.toUpperCase(), fontSize: 18),
      ),
      body: !_loaded
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              key: const ValueKey('store_page'),
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              children: [
                if (catalog == null)
                  Container(
                    key: const ValueKey('store_page_empty'),
                    padding: const EdgeInsets.all(18),
                    decoration: AppTheme.glassmorphism(),
                    child: const Text(
                      'Aucun prix relevé dans ce magasin pour l\'instant.',
                      style: TextStyle(color: AppTheme.textSecondary, height: 1.4),
                    ),
                  )
                else
                  for (final status in StoreProductStatus.values)
                    if (catalog.withStatus(status) case final products when products.isNotEmpty) ...[
                      _SectionTitle(section: _section(status), status: status, count: products.length),
                      for (final product in products)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: StoreProductRow(product: product, onTap: () => _openProduct(product)),
                        ),
                    ],
              ],
            ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final (String, IconData, Color) section;
  final StoreProductStatus status;
  final int count;

  const _SectionTitle({required this.section, required this.status, required this.count});

  @override
  Widget build(BuildContext context) {
    final (title, icon, color) = section;
    return Padding(
      key: ValueKey('store_section_${status.name}'),
      padding: const EdgeInsets.only(top: 10, bottom: 10),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '$title ($count)',
              style: TextStyle(color: color, fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}
