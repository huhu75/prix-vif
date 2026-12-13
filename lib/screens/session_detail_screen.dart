import 'package:flutter/material.dart';
import '../theme.dart';
import '../models.dart';
import '../services/scan_repository.dart';
import '../widgets/undo_snack_bar.dart';
import '../widgets/article_edit_dialog.dart';
import '../widgets/price_card.dart';
import '../widgets/magic_title.dart';
import '../widgets/nav_buttons.dart';
import '../utils/price_format.dart';

/// Détail d'une session. Avec un [repository], chaque article peut être
/// modifié ou supprimé (appui sur la carte) ; [onChanged] est appelé ensuite.
class SessionDetailScreen extends StatefulWidget {
  final ScanSession session;
  final VoidCallback onBack;
  final ScanRepository? repository;
  final Future<void> Function()? onChanged;

  const SessionDetailScreen({
    super.key,
    required this.session,
    required this.onBack,
    this.repository,
    this.onChanged,
  });

  @override
  State<SessionDetailScreen> createState() => _SessionDetailScreenState();
}

class _SessionDetailScreenState extends State<SessionDetailScreen> {
  late ScanSession session = widget.session;

  Future<void> _editItem(ScannedItem item) async {
    final repository = widget.repository;
    if (repository == null) return;
    final result = await showArticleEditDialog(context, item);
    if (result == null || !mounted) return;

    final messenger = ScaffoldMessenger.of(context);
    final onChanged = widget.onChanged;
    final previous = session;
    final List<ScannedItem> items;
    UndoableChange? deletion;
    switch (result) {
      case ArticleUpdated(item: final updated):
        await repository.updateArticle(updated);
        items = [for (final i in session.items) i.id == updated.id ? updated : i];
      case ArticleDeleted():
        // Tout de suite, avec « Annuler » quelques secondes (v2.12.0)
        deletion = await repository.undoable(() => repository.deleteArticle(item.id));
        items = session.items.where((i) => i.id != item.id).toList();
    }
    await widget.onChanged?.call();
    if (deletion != null) {
      final change = deletion;
      showUndoSnackBar(messenger, 'Article supprimé : ${item.name}', onUndo: () async {
        await repository.undo(change);
        await onChanged?.call();
        if (mounted) setState(() => session = previous);
      });
    } else {
      messenger.showSnackBar(const SnackBar(content: Text('Article modifié'), duration: Duration(seconds: 2)));
    }
    if (!mounted) return;

    if (items.isEmpty) {
      // Dernier article supprimé : la session n'existe plus
      widget.onBack();
      return;
    }
    setState(() {
      session = ScanSession(
        id: session.id,
        items: items,
        date: session.date,
        endDate: session.endDate,
        storeName: session.storeName,
        type: session.type,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final stores = session.items.map((i) => i.storeName).whereType<String>().toSet();
    final onBack = widget.onBack;
    
    return Scaffold(
      backgroundColor: AppTheme.backgroundDark,
      appBar: AppBar(
        title: const NeonTitle(text: 'DÉTAILS', fontSize: 22),
        leading: AppBackButton(onPressed: onBack),
      ),
      body: Column(
        children: [
          // En-tête
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _formatDate(session.date),
                            style: theme.textTheme.headlineSmall?.copyWith(
                              color: AppTheme.textPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            stores.join(' • '),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: AppTheme.primary,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    _buildScanTypeBadge(session.type),
                  ],
                ),
              ],
            ),
          ),
          
          // Statistiques
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                _StatItem(
                  icon: Icons.shopping_bag,
                  label: 'Articles',
                  value: session.items.length.toString(),
                ),
                const SizedBox(width: 12),
                _StatItem(
                  icon: Icons.euro,
                  label: 'Total',
                  value: formatPriceNumber(session.totalAmount),
                  suffix: '€',
                ),
                const SizedBox(width: 12),
                _StatItem(
                  icon: Icons.access_time,
                  label: 'Durée',
                  value: _formatDuration(session),
                ),
              ],
            ),
          ),
          
          if (widget.repository != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text(
                'Touche un article pour corriger son prix, sa contenance ou son magasin.',
                style: theme.textTheme.bodySmall?.copyWith(color: AppTheme.textMuted),
              ),
            ),

          const SizedBox(height: 16),
          
          // Liste des articles
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: session.items.length,
              itemBuilder: (context, index) {
                final item = session.items[index];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: PriceCard(
                    item: item,
                    onTap: widget.repository != null ? () => _editItem(item) : null,
                    showQuantity: true,
                    showDate: true,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  String _formatDate(DateTime date) {
    final now = DateTime.now();
    final difference = now.difference(date);
    
    if (difference.inDays == 0) {
      return 'Aujourd\'hui';
    } else if (difference.inDays == 1) {
      return 'Hier';
    } else {
      return '${date.day}/${date.month}/${date.year}';
    }
  }

  String _formatDuration(ScanSession session) {
    if (session.endDate == null) {
      return '-';
    }
    
    final duration = session.endDate!.difference(session.date);
    
    if (duration.inMinutes < 1) {
      return '< 1m';
    } else if (duration.inHours < 1) {
      return '${duration.inMinutes}m';
    } else {
      return '${duration.inHours}h${(duration.inMinutes % 60).toString().padLeft(2, '0')}m';
    }
  }

  Widget _buildScanTypeBadge(String type) {
    Color color;
    String label;
    IconData icon;
    
    switch (type) {
      case 'ticket':
        color = AppTheme.secondary;
        label = 'Ticket';
        icon = Icons.receipt_long;
        break;
      case 'barcode':
      default:
        color = AppTheme.accent;
        label = 'Code-barres';
        icon = Icons.qr_code_scanner;
    }
    
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color, width: 1),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

// Élément de stat
class _StatItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final String? suffix;

  const _StatItem({
    required this.icon,
    required this.label,
    required this.value,
    this.suffix,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    
    return Expanded(
      child: Container(
        decoration: AppTheme.glassmorphism(),
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 16, color: AppTheme.primary),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: AppTheme.textSecondary,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  value,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    color: AppTheme.primary,
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                  ),
                ),
                if (suffix != null) ...[
                  const SizedBox(width: 2),
                  Text(
                    suffix!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: AppTheme.textSecondary,
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
