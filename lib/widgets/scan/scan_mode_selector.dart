// Bascule entre le scan de code-barres et la photo de ticket (pastille
// compacte en haut du scanner plein écran)
import 'package:flutter/material.dart';
import '../../theme.dart';

/// Bascule Code-barres / Ticket ; [onChanged] reçoit `true` pour le mode code-barres.
class ScanModeSelector extends StatelessWidget {
  final bool isBarcodeMode;
  final ValueChanged<bool> onChanged;

  const ScanModeSelector({super.key, required this.isBarcodeMode, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _option(key: 'scan_mode_barcode', label: 'Code-barres', icon: Icons.qr_code_scanner, selected: isBarcodeMode, value: true),
          _option(key: 'scan_mode_ticket', label: 'Ticket', icon: Icons.receipt_long, selected: !isBarcodeMode, value: false),
        ],
      ),
    );
  }

  Widget _option({
    required String key,
    required String label,
    required IconData icon,
    required bool selected,
    required bool value,
  }) {
    return GestureDetector(
      key: ValueKey(key),
      onTap: () => onChanged(value),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          gradient: selected
              ? const LinearGradient(colors: [AppTheme.accent, AppTheme.primary])
              : null,
          borderRadius: BorderRadius.circular(20),
          boxShadow: selected ? [BoxShadow(color: AppTheme.primary.withValues(alpha: 0.5), blurRadius: 12)] : null,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: selected ? AppTheme.backgroundDark : Colors.white70),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                color: selected ? AppTheme.backgroundDark : Colors.white70,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
