import 'package:flutter/material.dart';

import '../../theme.dart';

/// Unités proposées pour la contenance d'un produit inconnu (un tap, sans
/// taper de lettres)
const List<String> contentsUnits = ['g', 'kg', 'ml', 'cl', 'L', 'pièces'];

/// Produit qu'Open Food Facts ne connaît pas et que personne n'a nommé : son
/// nom, sa contenance, ou « Chercher sa fiche ». Rien n'est obligatoire pour
/// enregistrer le prix ; le nom sert à le retrouver la prochaine fois.
class UnknownProductCard extends StatelessWidget {
  /// Code-barres scanné ou tapé, vide pour un produit sans code-barres
  final String barcode;
  final TextEditingController name;

  /// Quantité de la contenance (« 500 »), avec son unité [unit] (« g »)
  final TextEditingController amount;
  final String? unit;
  final ValueChanged<String?> onUnitChanged;

  /// Nom ou quantité modifiés
  final VoidCallback onChanged;

  /// « Chercher sa fiche » (recherche Open Food Facts), `null` pour le masquer
  final VoidCallback? onFindProduct;

  const UnknownProductCard({
    super.key,
    required this.barcode,
    required this.name,
    required this.amount,
    required this.unit,
    required this.onUnitChanged,
    required this.onChanged,
    this.onFindProduct,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasBarcode = barcode.isNotEmpty;
    return Container(
      key: const ValueKey('scan_result_unknown'),
      padding: const EdgeInsets.all(14),
      decoration: AppTheme.glassmorphism().copyWith(
        border: Border.all(color: AppTheme.warning.withValues(alpha: 0.45)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: AppTheme.warning.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  hasBarcode ? Icons.help_outline_rounded : Icons.edit_note_rounded,
                  color: AppTheme.warning,
                  size: 28,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      hasBarcode ? 'Produit inconnu' : 'Nouveau produit',
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: AppTheme.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      hasBarcode
                          ? 'Code-barres $barcode : pas trouvé sur Open Food Facts'
                          : 'Sans code-barres : tu le retrouveras par son nom',
                      style: theme.textTheme.bodySmall?.copyWith(color: AppTheme.textMuted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            key: const ValueKey('scan_result_name'),
            controller: name,
            onChanged: (_) => onChanged(),
            textCapitalization: TextCapitalization.sentences,
            textInputAction: TextInputAction.done,
            style: const TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.w600),
            decoration: const InputDecoration(
              labelText: 'Nom du produit',
              hintText: 'ex. Petit Beurre Lu',
              prefixIcon: Icon(Icons.label_outline),
              isDense: true,
            ),
          ),
          const SizedBox(height: 12),
          Text('Contenance', style: theme.textTheme.labelLarge?.copyWith(color: AppTheme.textSecondary)),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 88,
                child: TextField(
                  key: const ValueKey('scan_result_amount'),
                  controller: amount,
                  onChanged: (_) => onChanged(),
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.w700),
                  decoration: const InputDecoration(
                    hintText: '500',
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(horizontal: 8, vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final u in contentsUnits)
                      ChoiceChip(
                        key: ValueKey('scan_result_unit_$u'),
                        label: Text(u),
                        selected: unit == u,
                        onSelected: (selected) => onUnitChanged(selected ? u : null),
                        visualDensity: VisualDensity.compact,
                        showCheckmark: false,
                        selectedColor: AppTheme.accent.withValues(alpha: 0.3),
                        labelStyle: TextStyle(
                          color: unit == u ? AppTheme.textPrimary : AppTheme.textSecondary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          if (onFindProduct != null) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              key: const ValueKey('scan_result_find_product'),
              onPressed: onFindProduct,
              icon: const Icon(Icons.travel_explore),
              label: const Text('Chercher sur Open Food Facts'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(46),
                foregroundColor: AppTheme.primary,
                side: BorderSide(color: AppTheme.primary.withValues(alpha: 0.5)),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
