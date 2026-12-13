// Contenance d'un produit (« 500 » + « g ») en un champ et un tap, pour
// comparer son prix au kg / L : Résultat du scan et fiche produit
import 'package:flutter/material.dart';

import '../theme.dart';
import '../utils/unit_price.dart';
import 'magic_button.dart';

/// Unités proposées pour une contenance (un tap, sans taper de lettres)
const List<String> contentsUnits = ['g', 'kg', 'ml', 'cl', 'L', 'pièces'];

/// Contenance saisie, `null` si la quantité ou l'unité manque
({double quantity, String unit})? parseContents(String amount, String? unit) {
  final value = double.tryParse(amount.trim().replaceAll(',', '.'));
  return value != null && value > 0 && unit != null ? (quantity: value, unit: unit) : null;
}

/// Quantité (« 500 ») et unité choisie parmi [contentsUnits]
class ContentsField extends StatelessWidget {
  final TextEditingController amount;
  final String? unit;
  final ValueChanged<String?> onUnitChanged;
  final VoidCallback onChanged;

  /// Préfixe des clés de test (`<prefix>_amount`, `<prefix>_unit_g`…)
  final String keyPrefix;
  final bool autofocus;

  const ContentsField({
    super.key,
    required this.amount,
    required this.unit,
    required this.onUnitChanged,
    required this.onChanged,
    this.keyPrefix = 'scan_result',
    this.autofocus = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 88,
          child: TextField(
            key: ValueKey('${keyPrefix}_amount'),
            controller: amount,
            autofocus: autofocus,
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
                  key: ValueKey('${keyPrefix}_unit_$u'),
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
    );
  }
}

/// Feuille « Contenance » de la fiche produit. Retourne la contenance
/// choisie, ou `null` si l'utilisateur annule.
Future<({double quantity, String unit})?> showContentsSheet(
  BuildContext context, {
  required String productName,
  PackageSize? current,
}) {
  return showModalBottomSheet<({double quantity, String unit})>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surfaceDark,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => _ContentsSheet(productName: productName, current: current),
  );
}

class _ContentsSheet extends StatefulWidget {
  final String productName;
  final PackageSize? current;

  const _ContentsSheet({required this.productName, required this.current});

  @override
  State<_ContentsSheet> createState() => _ContentsSheetState();
}

class _ContentsSheetState extends State<_ContentsSheet> {
  late final TextEditingController _amount;
  String? _unit;

  @override
  void initState() {
    super.initState();
    // Contenance connue : pré-remplie (« 500 g » → 500 + g)
    final current = widget.current == null ? null : formatPackageSize(widget.current!).split(' ');
    _amount = TextEditingController(text: current?.first ?? '');
    _unit = current == null ? null : (current.last == 'pièce' ? 'pièces' : current.last);
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final contents = parseContents(_amount.text, _unit);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.scale_outlined, color: AppTheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.productName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.w700, fontSize: 16),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            const Text(
              'Sa contenance, pour comparer son prix au kg / L avec les autres produits.',
              style: TextStyle(color: AppTheme.textSecondary, fontSize: 12),
            ),
            const SizedBox(height: 14),
            ContentsField(
              amount: _amount,
              unit: _unit,
              onUnitChanged: (unit) => setState(() => _unit = unit),
              onChanged: () => setState(() {}),
              keyPrefix: 'contents_sheet',
              autofocus: widget.current == null,
            ),
            const SizedBox(height: 16),
            MagicButton(
              key: const ValueKey('contents_sheet_save'),
              text: 'ENREGISTRER',
              icon: Icons.check,
              onPressed: contents == null ? null : () => Navigator.of(context).pop(contents),
            ),
          ],
        ),
      ),
    );
  }
}
