// La liste de courses (v2.5.0) : chaque produit avec sa quantité modifiable,
// son meilleur prix connu, et la synthèse des magasins au-dessus.
// En magasin (v2.10.0) : cases à cocher (les cochés passent dans « Dans le
// caddie »), « Retirer les cochés », affichage « Par magasin » et « Je suis
// chez X », tout en bas, sous le pouce.
import 'package:flutter/material.dart';

import '../../analytics/analytics.dart';
import '../../models.dart';
import '../../models/hive_models.dart';
import '../../services/scan_repository.dart';
import '../../theme.dart';
import '../../utils/unit_price.dart';
import '../dashboard/dashboard_card.dart';
import '../scan/store_picker_sheet.dart';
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
  bool _byStore = false;
  String? _here;

  @override
  void initState() {
    super.initState();
    _list = widget.repository.getShoppingList();
    _byStore = widget.repository.shoppingListByStore;
    _here = widget.repository.getShoppingHere();
  }

  @override
  void didUpdateWidget(ShoppingListView oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Rechargement de l'app (scan enregistré, produit ajouté) : la liste a pu
    // changer, un produit scanné a pu se cocher
    if (!identical(oldWidget.sessions, widget.sessions)) {
      _list = widget.repository.getShoppingList();
      _here = widget.repository.getShoppingHere();
    }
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

  Future<void> _toggle(ShoppingListItem item) async {
    await widget.repository.setShoppingListChecked(item.productKey, !item.checked);
    await _refresh();
  }

  Future<void> _removeChecked() async {
    final messenger = ScaffoldMessenger.of(context);
    final removed = await widget.repository.removeCheckedFromShoppingList();
    await _refresh();
    messenger.showSnackBar(SnackBar(
      content: Text(removed == 1 ? '1 produit retiré de ta liste' : '$removed produits retirés de ta liste'),
      duration: const Duration(seconds: 2),
    ));
  }

  /// « Je suis chez… » : les magasins où la liste a des prix d'abord
  Future<void> _pickHere(ShoppingListAnalysis analysis) async {
    final stores = <String>[];
    for (final store in [...analysis.stores.map((s) => s.storeName), ...widget.repository.getAllKnownStores()]) {
      if (storeKeyIn(stores, store) == null) stores.add(store);
    }
    final chosen = await showStorePickerSheet(
      context,
      stores: stores,
      current: _here,
      title: 'Tu es dans quel magasin ?',
    );
    if (chosen == null) return;
    await widget.repository.setShoppingHere(chosen);
    // Le magasin où l'on est devient aussi celui pré-rempli au scan
    await widget.repository.saveSelectedStore(chosen);
    if (mounted) setState(() => _here = chosen);
  }

  Future<void> _clearHere() async {
    await widget.repository.setShoppingHere(null);
    if (mounted) setState(() => _here = null);
  }

  Future<void> _setByStore(bool byStore) async {
    setState(() => _byStore = byStore);
    await widget.repository.setShoppingListByStore(byStore);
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
    final here = _here;
    final sections = _byStore
        ? storeSections(analysis.entries, here: here)
        : listSections(analysis.entries, here: here);
    final checkedCount = _list.where((item) => item.checked).length;
    return Column(
      children: [
        Expanded(
          child: ListView(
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
              for (final section in sections) ...[
                _SectionHeader(section: section, here: here),
                for (final entry in section.entries) ...[
                  _ListItemTile(
                    entry: entry,
                    hereAdvice: here == null ? null : HereAdvice.of(entry, here),
                    onTap: () => widget.onProductTap(entry.item.productId, entry.item.name),
                    onToggle: () => _toggle(entry.item),
                    onQuantity: (q) => _setQuantity(entry.item, q),
                    onRemove: () => _remove(entry.item),
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ],
          ),
        ),
        _InStoreBar(
          here: here,
          byStore: _byStore,
          checkedCount: checkedCount,
          onPickHere: () => _pickHere(analysis),
          onClearHere: _clearHere,
          onByStore: _setByStore,
          onRemoveChecked: _removeChecked,
        ),
      ],
    );
  }
}

/// Titre d'un groupe : « À prendre chez Leclerc (4) », « Dans le caddie (2) »…
class _SectionHeader extends StatelessWidget {
  final ShoppingListSection section;
  final String? here;

  const _SectionHeader({required this.section, required this.here});

  @override
  Widget build(BuildContext context) {
    final count = section.entries.length;
    final (IconData icon, Color color, String? title) = switch (section.kind) {
      ListSectionKind.toTake => (
          Icons.sort,
          AppTheme.textSecondary,
          here == null ? null : 'Triée pour $here : le moins cher ici d\'abord',
        ),
      ListSectionKind.here => (Icons.where_to_vote, AppTheme.success, 'À prendre ici, chez ${section.store} ($count)'),
      ListSectionKind.store => (Icons.storefront, AppTheme.accent, 'À prendre chez ${section.store} ($count)'),
      ListSectionKind.noPrice => (Icons.help_outline, AppTheme.textMuted, 'Pas encore de prix ($count)'),
      ListSectionKind.checked => (Icons.shopping_cart_checkout, AppTheme.success, 'Dans le caddie ($count)'),
    };
    if (title == null) return const SizedBox(height: 8);
    final small = section.kind == ListSectionKind.toTake;
    return Padding(
      key: ValueKey('list_section_${section.kind.name}${section.store == null ? '' : '_${section.store}'}'),
      padding: EdgeInsets.fromLTRB(4, small ? 4 : 14, 4, 8),
      child: Row(
        children: [
          Icon(icon, color: color, size: small ? 16 : 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: small
                  ? Theme.of(context).textTheme.bodySmall?.copyWith(color: AppTheme.textSecondary)
                  : Theme.of(context).textTheme.titleSmall?.copyWith(color: color, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _ListItemTile extends StatelessWidget {
  final ShoppingListEntry entry;

  /// Le produit face au magasin où l'on est (« Je suis chez X »)
  final HereAdvice? hereAdvice;
  final VoidCallback onTap;
  final VoidCallback onToggle;
  final void Function(double quantity) onQuantity;
  final VoidCallback onRemove;

  const _ListItemTile({
    required this.entry,
    required this.hereAdvice,
    required this.onTap,
    required this.onToggle,
    required this.onQuantity,
    required this.onRemove,
  });

  /// La ligne sous le nom : le meilleur prix, ou ce que vaut le produit ici
  (String, Color) _subtitle() {
    final advice = hereAdvice;
    if (advice == null) {
      if (entry.latestPriceByStore.isEmpty) return ('Aucun prix relevé', AppTheme.textMuted);
      final cheapest = entry.cheapest;
      final unit = entry.cheapestUnitPrice;
      return (
        'moins cher : ${formatEuros(cheapest.value)} chez ${cheapest.key}${unit == null ? '' : ' · ${unit.format()}'}',
        AppTheme.success,
      );
    }
    return switch (advice.status) {
      HereStatus.best => advice.compared
          ? ('${formatEuros(advice.priceHere!)} ici · le moins cher', AppTheme.success)
          : ('${formatEuros(advice.priceHere!)} ici', AppTheme.textSecondary),
      HereStatus.cheaperElsewhere => (
          '${formatEuros(advice.priceHere!)} ici · ${formatEuros(advice.saving!)} de moins chez ${advice.elsewhere!.key}',
          AppTheme.warning,
        ),
      HereStatus.notSeenHere => (
          'Pas encore relevé ici · ${formatEuros(advice.elsewhere!.value)} chez ${advice.elsewhere!.key}',
          AppTheme.textMuted,
        ),
      HereStatus.noPrice => ('Aucun prix relevé', AppTheme.textMuted),
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final item = entry.item;
    final image = item.imageUrl;
    final hasImage = image != null && image.startsWith('http') && !image.contains('placeholder');
    final (subtitle, subtitleColor) = _subtitle();
    return DashboardCard(
      key: ValueKey('list_item_${item.productKey}'),
      padding: const EdgeInsets.fromLTRB(2, 8, 6, 8),
      child: Opacity(
        opacity: item.checked ? 0.6 : 1,
        child: Row(
          children: [
            // Case à cocher : grande, à gauche de chaque ligne
            IconButton(
              key: ValueKey('list_check_${item.productKey}'),
              tooltip: item.checked ? 'Décocher' : 'Cocher',
              onPressed: onToggle,
              iconSize: 30,
              icon: Icon(
                item.checked ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                color: item.checked ? AppTheme.success : AppTheme.textSecondary,
              ),
            ),
            InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                width: 44,
                height: 44,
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
                      item.quantity == 1 || !item.checked ? item.name : '${item.name} × ${formatAmount(item.quantity)}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: AppTheme.textPrimary,
                        fontWeight: FontWeight.w600,
                        decoration: item.checked ? TextDecoration.lineThrough : null,
                        decorationColor: AppTheme.textSecondary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      key: ValueKey('list_subtitle_${item.productKey}'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(color: subtitleColor),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 4),
            // Quantité : − nombre + ; à 1, « − » devient la corbeille
            if (!item.checked)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  item.quantity <= 1
                      ? IconButton(
                          key: ValueKey('list_remove_${item.productKey}'),
                          tooltip: 'Retirer de la liste',
                          visualDensity: VisualDensity.compact,
                          onPressed: onRemove,
                          icon: const Icon(Icons.delete_outline, color: AppTheme.textMuted),
                        )
                      : IconButton(
                          key: ValueKey('list_qty_minus_${item.productKey}'),
                          visualDensity: VisualDensity.compact,
                          onPressed: () => onQuantity(item.quantity - 1),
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
          ],
        ),
      ),
    );
  }
}

/// En bas, sous le pouce : « Retirer les cochés », « Je suis chez X » et
/// l'affichage « Par magasin »
class _InStoreBar extends StatelessWidget {
  final String? here;
  final bool byStore;
  final int checkedCount;
  final VoidCallback onPickHere;
  final VoidCallback onClearHere;
  final ValueChanged<bool> onByStore;
  final VoidCallback onRemoveChecked;

  const _InStoreBar({
    required this.here,
    required this.byStore,
    required this.checkedCount,
    required this.onPickHere,
    required this.onClearHere,
    required this.onByStore,
    required this.onRemoveChecked,
  });

  @override
  Widget build(BuildContext context) {
    final here = this.here;
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
    return Container(
      key: const ValueKey('list_in_store_bar'),
      // En bas, 34 px laissés au bouton Scanner qui dépasse de la barre de
      // navigation (comme la recherche de Produits)
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 34),
      decoration: BoxDecoration(
        color: AppTheme.surfaceDark.withValues(alpha: 0.96),
        border: Border(top: BorderSide(color: AppTheme.primary.withValues(alpha: 0.25))),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (checkedCount > 0) ...[
            SizedBox(
              height: 48,
              child: FilledButton.icon(
                key: const ValueKey('remove_checked'),
                style: FilledButton.styleFrom(
                  backgroundColor: AppTheme.success,
                  foregroundColor: Colors.white,
                  shape: shape,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
                onPressed: onRemoveChecked,
                icon: const Icon(Icons.playlist_remove),
                label: Text('Retirer les cochés ($checkedCount)'),
              ),
            ),
            const SizedBox(height: 8),
          ],
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 44,
                  child: here == null
                      ? OutlinedButton.icon(
                          key: const ValueKey('list_here'),
                          style: OutlinedButton.styleFrom(
                            shape: shape,
                            foregroundColor: AppTheme.accent,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            minimumSize: const Size(0, 44),
                            textStyle: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                          ),
                          onPressed: onPickHere,
                          icon: const Icon(Icons.storefront, size: 20),
                          label: const Text('Je suis chez…', overflow: TextOverflow.ellipsis),
                        )
                      : Material(
                          color: AppTheme.primary.withValues(alpha: 0.22),
                          shape: shape.copyWith(side: BorderSide(color: AppTheme.primary.withValues(alpha: 0.6))),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            key: const ValueKey('list_here'),
                            onTap: onPickHere,
                            child: Row(
                              children: [
                                const SizedBox(width: 12),
                                const Icon(Icons.where_to_vote, color: AppTheme.accent, size: 20),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Je suis chez $here',
                                    key: const ValueKey('list_here_label'),
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.w700),
                                  ),
                                ),
                                IconButton(
                                  key: const ValueKey('list_here_clear'),
                                  tooltip: 'Je ne suis plus en magasin',
                                  visualDensity: VisualDensity.compact,
                                  onPressed: onClearHere,
                                  icon: const Icon(Icons.close, size: 18, color: AppTheme.textSecondary),
                                ),
                              ],
                            ),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                height: 44,
                child: FilterChip(
                  key: const ValueKey('list_by_store'),
                  label: const Text('Par magasin'),
                  avatar: byStore ? null : const Icon(Icons.storefront_outlined, size: 18, color: AppTheme.textSecondary),
                  selected: byStore,
                  onSelected: onByStore,
                  showCheckmark: true,
                  checkmarkColor: AppTheme.accent,
                  selectedColor: AppTheme.primary.withValues(alpha: 0.25),
                  backgroundColor: AppTheme.surfaceLight.withValues(alpha: 0.4),
                  shape: shape,
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
