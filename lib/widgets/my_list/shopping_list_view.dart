// La liste de courses (v2.5.0) : chaque produit avec sa quantité modifiable,
// son meilleur prix connu, et la synthèse des magasins au-dessus.
import 'package:flutter/material.dart';

import '../../analytics/analytics.dart';
import '../../models.dart';
import '../../models/hive_models.dart';
import '../../services/scan_repository.dart';
import '../../theme.dart';
import '../../utils/unit_price.dart';
import '../dashboard/dashboard_card.dart';
import 'list_synthesis_card.dart';

class ShoppingListView extends StatefulWidget {
  final List<ScanSession> sessions;
  final ScanRepository repository;
  final void Function(String productId, String productName) onProductTap;

  /// Appelé après chaque modification de la liste (pour recharger l'app)
  final Future<void> Function()? onChanged;

  const ShoppingListView({
    super.key,
    required this.sessions,
    required this.repository,
    required this.onProductTap,
    this.onChanged,
  });

  @override
  State<ShoppingListView> createState() => _ShoppingListViewState();
}

class _ShoppingListViewState extends State<ShoppingListView> {
  List<ShoppingListItem> _list = const [];

  @override
  void initState() {
    super.initState();
    _list = widget.repository.getShoppingList();
  }

  Future<void> _refresh() async {
    await widget.onChanged?.call();
    if (mounted) setState(() => _list = widget.repository.getShoppingList());
  }

  Future<void> _setQuantity(ShoppingListItem item, double quantity) async {
    await widget.repository.setShoppingListQuantity(item.productKey, quantity);
    await _refresh();
  }

  Future<void> _remove(ShoppingListItem item) async {
    await widget.repository.removeFromShoppingList(item.productKey);
    await _refresh();
  }

  Future<void> _clear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: AppTheme.surfaceDark,
        title: const Text('Vider la liste ?'),
        content: const Text('Tous les produits de ta liste de courses seront retirés.'),
        actions: [
          TextButton(onPressed: () => Navigator.of(dialogContext).pop(false), child: const Text('Annuler')),
          FilledButton(
            key: const ValueKey('confirm_clear_list'),
            style: FilledButton.styleFrom(backgroundColor: AppTheme.error),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Vider'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.repository.clearShoppingList();
      await _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final analysis = ShoppingListAnalysis.calculate(widget.sessions, _list);
    return ListView(
      key: const ValueKey('shopping_list_view'),
      padding: const EdgeInsets.all(16),
      children: [
        ListSynthesisCard(analysis: analysis),
        const SizedBox(height: 24),
        Row(
          children: [
            const Icon(Icons.playlist_add_check, color: AppTheme.primary, size: 20),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                'Ma liste (${_list.length})',
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: AppTheme.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
              ),
            ),
            const Spacer(),
            TextButton.icon(
              key: const ValueKey('clear_list'),
              onPressed: _list.isEmpty ? null : _clear,
              icon: const Icon(Icons.delete_sweep_outlined, size: 18),
              label: const Text('Vider'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        for (final item in analysis.entries) ...[
          _ListItemTile(
            entry: item,
            onTap: () => widget.onProductTap(item.item.productId, item.item.name),
            onQuantity: (q) => _setQuantity(item.item, q),
            onRemove: () => _remove(item.item),
          ),
          const SizedBox(height: 8),
        ],
      ],
    );
  }
}

class _ListItemTile extends StatelessWidget {
  final ShoppingListEntry entry;
  final VoidCallback onTap;
  final void Function(double quantity) onQuantity;
  final VoidCallback onRemove;

  const _ListItemTile({
    required this.entry,
    required this.onTap,
    required this.onQuantity,
    required this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final item = entry.item;
    final image = item.imageUrl;
    final hasImage = image != null && image.startsWith('http') && !image.contains('placeholder');
    final cheapest = entry.latestPriceByStore.isEmpty ? null : entry.cheapest;
    return DashboardCard(
      key: ValueKey('list_item_${item.productKey}'),
      padding: const EdgeInsets.all(10),
      child: Row(
        children: [
          InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: hasImage ? 0.95 : 0.06),
                borderRadius: BorderRadius.circular(12),
              ),
              clipBehavior: Clip.antiAlias,
              child: hasImage
                  ? Image.network(image, fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const Icon(Icons.shopping_bag_outlined, color: AppTheme.textMuted))
                  : const Icon(Icons.shopping_bag_outlined, color: AppTheme.textMuted, size: 22),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: InkWell(
              onTap: onTap,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(color: AppTheme.textPrimary, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    cheapest == null
                        ? 'Aucun prix relevé'
                        : 'moins cher : ${formatEuros(cheapest.value)} chez ${cheapest.key}'
                              '${entry.cheapestUnitPrice == null ? '' : ' · ${entry.cheapestUnitPrice!.format()}'}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cheapest == null ? AppTheme.textMuted : AppTheme.success,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          // Quantité : − nombre +
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              IconButton(
                key: ValueKey('list_qty_minus_${item.productKey}'),
                visualDensity: VisualDensity.compact,
                onPressed: item.quantity <= 1 ? null : () => onQuantity(item.quantity - 1),
                icon: const Icon(Icons.remove_circle_outline, color: AppTheme.accent),
              ),
              Text(
                formatAmount(item.quantity),
                key: ValueKey('list_qty_${item.productKey}'),
                style: const TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.w800, fontSize: 16),
              ),
              IconButton(
                key: ValueKey('list_qty_plus_${item.productKey}'),
                visualDensity: VisualDensity.compact,
                onPressed: item.quantity >= 99 ? null : () => onQuantity(item.quantity + 1),
                icon: const Icon(Icons.add_circle_outline, color: AppTheme.accent),
              ),
            ],
          ),
          IconButton(
            key: ValueKey('list_remove_${item.productKey}'),
            visualDensity: VisualDensity.compact,
            onPressed: onRemove,
            icon: const Icon(Icons.close, color: AppTheme.textMuted, size: 18),
          ),
        ],
      ),
    );
  }
}
