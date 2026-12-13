// Choix du magasin au moment d'enregistrer un prix ou un ticket
import 'package:flutter/material.dart';

import '../../theme.dart';

/// Feuille « Dans quel magasin ? » : un tap sur un magasin connu, ou un nom
/// tapé dans « Autre magasin ». Retourne le magasin choisi, `null` si fermée.
Future<String?> showStorePickerSheet(
  BuildContext context, {
  required List<String> stores,
  String? current,
  String title = 'Dans quel magasin ?',
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppTheme.surfaceDark,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => _StorePickerSheet(stores: stores, current: current, title: title),
  );
}

class _StorePickerSheet extends StatefulWidget {
  final List<String> stores;
  final String? current;
  final String title;

  const _StorePickerSheet({required this.stores, required this.current, required this.title});

  @override
  State<_StorePickerSheet> createState() => _StorePickerSheetState();
}

class _StorePickerSheetState extends State<_StorePickerSheet> {
  final TextEditingController _other = TextEditingController();

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  void _chooseOther() {
    final name = _other.text.trim();
    if (name.isNotEmpty) Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          key: const ValueKey('store_picker_sheet'),
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppTheme.textSecondary.withValues(alpha: 0.3),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                widget.title,
                style: const TextStyle(color: AppTheme.textPrimary, fontSize: 20, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final store in widget.stores)
                    ChoiceChip(
                      key: ValueKey('store_pick_$store'),
                      label: Text(store),
                      selected: store == widget.current,
                      onSelected: (_) => Navigator.of(context).pop(store),
                      selectedColor: AppTheme.primary.withValues(alpha: 0.3),
                      backgroundColor: AppTheme.surfaceLight,
                      showCheckmark: false,
                      labelStyle: const TextStyle(fontSize: 15),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const ValueKey('store_pick_other'),
                      controller: _other,
                      textCapitalization: TextCapitalization.words,
                      onSubmitted: (_) => _chooseOther(),
                      decoration: const InputDecoration(
                        labelText: 'Autre magasin',
                        hintText: 'Lidl Bastille',
                        isDense: true,
                        prefixIcon: Icon(Icons.add_business_outlined),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    key: const ValueKey('store_pick_other_confirm'),
                    onPressed: _chooseOther,
                    child: const Text('Choisir'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
