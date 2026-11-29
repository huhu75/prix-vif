// Feuille « + Ma liste » : choisir la quantité d'un produit avant de
// l'ajouter à la liste de courses (v2.5.0). Retourne la quantité choisie,
// ou `null` si l'utilisateur annule.
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme.dart';
import 'magic_button.dart';

Future<double?> showShoppingListQuantitySheet(
  BuildContext context, {
  required String productName,
  double initialQuantity = 1,
  required bool alreadyInList,
}) {
  return showModalBottomSheet<double>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surfaceDark,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (sheetContext) {
      return _QuantitySheet(
        productName: productName,
        initialQuantity: initialQuantity,
        alreadyInList: alreadyInList,
      );
    },
  );
}

class _QuantitySheet extends StatefulWidget {
  final String productName;
  final double initialQuantity;
  final bool alreadyInList;

  const _QuantitySheet({
    required this.productName,
    required this.initialQuantity,
    required this.alreadyInList,
  });

  @override
  State<_QuantitySheet> createState() => _QuantitySheetState();
}

class _QuantitySheetState extends State<_QuantitySheet> {
  late double _quantity = widget.initialQuantity;
  final _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    _controller.text = _format(_quantity);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  static String _format(double value) =>
      value == value.roundToDouble() ? value.toInt().toString() : value.toStringAsFixed(1);

  void _set(double value) {
    setState(() {
      _quantity = value < 1 ? 1 : (value > 99 ? 99 : value);
      _controller.text = _format(_quantity);
    });
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.playlist_add, color: AppTheme.primary),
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
            Text(
              widget.alreadyInList ? 'Déjà dans ta liste : change la quantité.' : 'Quelle quantité ?',
              style: const TextStyle(color: AppTheme.textSecondary, fontSize: 12),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  key: const ValueKey('list_qty_minus'),
                  onPressed: _quantity <= 1 ? null : () => _set(_quantity - 1),
                  icon: const Icon(Icons.remove_circle_outline, size: 32, color: AppTheme.accent),
                ),
                SizedBox(
                  width: 90,
                  child: TextField(
                    key: const ValueKey('list_qty_field'),
                    controller: _controller,
                    textAlign: TextAlign.center,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                    style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: AppTheme.textPrimary),
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      contentPadding: EdgeInsets.symmetric(vertical: 8),
                    ),
                    onChanged: (text) {
                      final value = double.tryParse(text.replaceAll(',', '.'));
                      if (value != null) _quantity = value < 1 ? 1 : (value > 99 ? 99 : value);
                    },
                  ),
                ),
                IconButton(
                  key: const ValueKey('list_qty_plus'),
                  onPressed: _quantity >= 99 ? null : () => _set(_quantity + 1),
                  icon: const Icon(Icons.add_circle_outline, size: 32, color: AppTheme.accent),
                ),
              ],
            ),
            const SizedBox(height: 16),
            MagicButton(
              key: const ValueKey('list_qty_confirm'),
              text: widget.alreadyInList ? 'METTRE À JOUR' : 'AJOUTER À MA LISTE',
              icon: Icons.check,
              onPressed: () => Navigator.of(context).pop(_quantity),
            ),
          ],
        ),
      ),
    );
  }
}
