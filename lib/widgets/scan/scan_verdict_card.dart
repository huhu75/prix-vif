// Le verdict du Résultat du scan, en gros en haut de l'écran : bon prix ici,
// ou combien de moins ailleurs ; puis l'évolution du prix dans ce magasin.
import 'package:flutter/material.dart';

import '../../analytics/analytics.dart';
import '../../theme.dart';

Color verdictColor(VerdictTone tone) => switch (tone) {
      VerdictTone.good => AppTheme.success,
      VerdictTone.warning => AppTheme.warning,
      VerdictTone.bad => AppTheme.error,
      VerdictTone.neutral => AppTheme.primary,
    };

class ScanVerdictCard extends StatelessWidget {
  final ScanVerdict verdict;

  const ScanVerdictCard({super.key, required this.verdict});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = verdictColor(verdict.tone);
    final icon = switch (verdict.tone) {
      VerdictTone.good => Icons.thumb_up_alt_rounded,
      VerdictTone.warning => Icons.storefront,
      VerdictTone.bad => Icons.block,
      VerdictTone.neutral => Icons.compare_arrows,
    };
    final evolution = verdict.evolution;

    return Container(
      key: const ValueKey('scan_verdict'),
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
      // Verre dépoli teinté par la couleur du verdict
      decoration: AppTheme.glassmorphism().copyWith(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color.withValues(alpha: 0.24), color.withValues(alpha: 0.06)],
        ),
        border: Border.all(color: color.withValues(alpha: 0.7), width: 1.5),
        boxShadow: [BoxShadow(color: color.withValues(alpha: 0.25), blurRadius: 18)],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: 0.2),
              border: Border.all(color: color.withValues(alpha: 0.6)),
            ),
            child: Icon(icon, color: color, size: 24),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  verdict.headline,
                  key: const ValueKey('scan_verdict_headline'),
                  style: theme.textTheme.titleLarge?.copyWith(
                    color: verdict.tone == VerdictTone.neutral ? AppTheme.textPrimary : color,
                    fontWeight: FontWeight.w800,
                    fontSize: 21,
                    height: 1.15,
                  ),
                ),
                if (verdict.detail case final detail?) ...[
                  const SizedBox(height: 4),
                  Text(detail, style: theme.textTheme.bodyMedium?.copyWith(color: AppTheme.textSecondary)),
                ],
                if (evolution != null) ...[
                  const SizedBox(height: 8),
                  _EvolutionPill(text: evolution, tone: verdict.evolutionTone),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// « +0,20 € (+8 %) depuis le 12/11 ici » : rouge si ça monte, vert si ça baisse
class _EvolutionPill extends StatelessWidget {
  final String text;
  final VerdictTone tone;

  const _EvolutionPill({required this.text, required this.tone});

  @override
  Widget build(BuildContext context) {
    final color = tone == VerdictTone.neutral ? AppTheme.textSecondary : verdictColor(tone);
    final icon = switch (tone) {
      VerdictTone.bad => Icons.trending_up,
      VerdictTone.good => Icons.trending_down,
      _ => Icons.trending_flat,
    };
    return Container(
      key: const ValueKey('scan_verdict_evolution'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: color, size: 16),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              style: TextStyle(color: color, fontWeight: FontWeight.w700, fontSize: 13),
            ),
          ),
        ],
      ),
    );
  }
}
