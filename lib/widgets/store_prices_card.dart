// Comparatif des magasins d'un produit déjà connu : où aller, où ne pas aller
import 'package:flutter/material.dart';

import '../analytics/analytics.dart';
import '../theme.dart';
import '../utils/dates.dart';
import '../utils/price_format.dart';
import '../utils/unit_price.dart';

/// Carte « Où l'acheter ? » d'un produit déjà vu : chaque magasin avec son
/// prix, le moins cher en vert (y aller), le plus cher en rouge (à éviter),
/// le magasin où l'on se trouve repéré « ici » et les prix anciens grisés
/// (à vérifier).
class StorePricesCard extends StatelessWidget {
  final ProductStorePrices prices;

  /// Magasin choisi dans le scanner
  final String? currentStore;

  /// Prix en cours de saisie dans [currentStore]
  final double? typedPrice;

  /// Contenance saisie sur le Résultat du scan (sinon celle connue du produit),
  /// pour le prix au kg / L de chaque magasin
  final PackageSize? size;

  /// Toucher un magasin (fiche produit : le changer, corriger son prix…) ;
  /// sans lui, les lignes ne réagissent pas
  final void Function(String store)? onStoreTap;

  /// Phrase de conclusion sous les magasins (le Résultat du scan l'affiche
  /// en gros au-dessus et la masque ici)
  final bool showVerdict;

  const StorePricesCard({
    super.key,
    required this.prices,
    this.currentStore,
    this.typedPrice,
    this.size,
    this.onStoreTap,
    this.showVerdict = true,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = buildStorePriceRows(prices, currentStore: currentStore, typedPrice: typedPrice, size: size);
    if (rows.isEmpty) return const SizedBox.shrink();
    final comparedCount = rows.where((r) => !r.isStale).length;

    return Container(
      key: const ValueKey('store_prices_card'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      // Même verre dépoli que les autres cartes de l'app
      decoration: AppTheme.glassmorphism().copyWith(
        border: Border.all(color: AppTheme.primary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.compare_arrows, color: AppTheme.primary, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  comparedCount >= 2
                      ? 'Où l\'acheter ? $comparedCount magasins comparés'
                      : 'Déjà vu dans ${rows.length} magasin${rows.length > 1 ? 's' : ''}',
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: AppTheme.textPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          for (final row in rows)
            _StorePriceRowTile(row: row, onTap: onStoreTap == null ? null : () => onStoreTap!(row.storeName)),
          if (showVerdict) ...[
            const SizedBox(height: 6),
            _verdict(theme, rows),
          ],
        ],
      ),
    );
  }

  /// Conclusion pour le magasin où l'on se trouve
  Widget _verdict(ThemeData theme, List<StorePriceRow> rows) {
    final fresh = rows.where((r) => !r.isStale).toList();
    final best = fresh.firstOrNull;
    final hereRow = rows.where((r) => r.isCurrentStore).firstOrNull;
    // Un prix ancien ici ne compte pas : comme s'il n'y en avait pas
    final here = hereRow == null || hereRow.isStale ? null : hereRow;
    final (Color color, String text) = switch (here?.role) {
      null when best == null => (AppTheme.textSecondary, 'Prix anciens : à revérifier en magasin.'),
      null when fresh.length == 1 => (
          AppTheme.textSecondary,
          currentStore == null
              ? 'Scanne-le dans un autre magasin pour comparer.'
              : 'Saisis le prix chez $currentStore pour comparer avec ${best!.storeName}.',
        ),
      null => (
          AppTheme.textSecondary,
          'Le moins cher : ${best!.storeName} à ${formatEuros(best.price)}'
              '${currentStore == null ? '' : '. Saisis le prix chez $currentStore pour comparer.'}',
        ),
      StorePriceRole.alone || StorePriceRole.stale => (
          AppTheme.textSecondary,
          'Scanne-le dans un autre magasin pour comparer.',
        ),
      StorePriceRole.best => (AppTheme.success, 'Tu es au bon endroit : c\'est ici le moins cher.'),
      StorePriceRole.avoid => (
          AppTheme.error,
          'Le plus cher ici : ${formatEuros(here!.diff)} de moins chez ${best!.storeName}.',
        ),
      StorePriceRole.other => (
          AppTheme.warning,
          '${formatEuros(here!.diff)} de plus ici que chez ${best!.storeName}.',
        ),
    };
    return Text(
      text,
      key: const ValueKey('store_prices_verdict'),
      style: theme.textTheme.bodySmall?.copyWith(color: color, fontWeight: FontWeight.w700),
    );
  }
}

class _StorePriceRowTile extends StatelessWidget {
  final StorePriceRow row;
  final VoidCallback? onTap;

  const _StorePriceRowTile({required this.row, this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (Color color, IconData? icon, String? label) = switch (row.role) {
      StorePriceRole.best => (AppTheme.success, Icons.emoji_events, 'Le moins cher · vas-y'),
      StorePriceRole.avoid => (AppTheme.error, Icons.block, 'À éviter · +${formatEuros(row.diff)}'),
      StorePriceRole.other => (AppTheme.textPrimary, null, '+${formatEuros(row.diff)}'),
      StorePriceRole.alone => (AppTheme.textPrimary, null, null),
      StorePriceRole.stale => (AppTheme.textMuted, Icons.history, 'Prix ancien, à vérifier'),
    };
    final date = row.date;
    final detail = [
      ?label,
      if (row.isTyped) 'prix saisi' else if (date != null) 'relevé ${formatAge(date)}',
    ].join(' · ');

    final tile = Container(
      key: ValueKey('store_price_row_${row.storeName}'),
      margin: const EdgeInsets.symmetric(vertical: 3),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: row.role == StorePriceRole.best || row.role == StorePriceRole.avoid
            ? color.withValues(alpha: 0.12)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        border: row.isCurrentStore ? Border.all(color: AppTheme.accent.withValues(alpha: 0.7)) : null,
      ),
      child: Row(
        children: [
          SizedBox(width: 22, child: icon == null ? null : Icon(icon, color: color, size: 18)),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        row.storeName,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: AppTheme.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (row.isCurrentStore) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: AppTheme.accent.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          'ici',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: AppTheme.accent,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                if (detail.isNotEmpty)
                  Text(
                    detail,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: label != null && row.role != StorePriceRole.other ? color : AppTheme.textMuted,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                formatEuros(row.price),
                style: theme.textTheme.titleMedium?.copyWith(
                  color: row.role == StorePriceRole.other || row.role == StorePriceRole.alone
                      ? AppTheme.textPrimary
                      : color,
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (row.unitPrice case final unitPrice?)
                Text(
                  unitPrice.format(),
                  key: ValueKey('store_price_unit_${row.storeName}'),
                  style: theme.textTheme.bodySmall?.copyWith(color: AppTheme.textMuted),
                ),
            ],
          ),
          if (onTap != null) ...[
            const SizedBox(width: 4),
            const Icon(Icons.edit_outlined, color: AppTheme.accent, size: 18),
          ],
        ],
      ),
    );
    final tap = onTap;
    if (tap == null) return tile;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: ValueKey('store_card_${row.storeName}'),
        onTap: tap,
        borderRadius: BorderRadius.circular(10),
        child: tile,
      ),
    );
  }
}
