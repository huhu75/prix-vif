// Section « Évolution du prix » de la fiche produit : une courbe par magasin
// et l'historique des prix relevés (un tap corrige un relevé)
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:syncfusion_flutter_charts/charts.dart';

import '../../models/product_analysis_models.dart';
import '../../theme.dart';
import '../../utils/unit_price.dart';
import '../dashboard/dashboard_card.dart';

class PriceEvolutionSection extends StatelessWidget {
  final ProductAnalysisResult analysis;

  /// Corrige un relevé (prix, magasin, contenance)
  final void Function(PricePoint point)? onEditPricePoint;

  const PriceEvolutionSection({super.key, required this.analysis, this.onEditPricePoint});

  @override
  Widget build(BuildContext context) {
    // Tous les relevés, du plus récent au plus ancien, avec leur magasin
    final points = [
      for (final entry in analysis.priceHistoryByStore.entries)
        for (final point in entry.value.pricePoints) (store: entry.key, point: point),
    ]..sort((a, b) => b.point.date.compareTo(a.point.date));

    return Column(
      key: const ValueKey('product_evolution_section'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (points.length >= 2) ...[
          _PriceChart(analysis: analysis),
          const SizedBox(height: 12),
        ],
        Container(
          decoration: AppTheme.glassmorphism(),
          padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
          child: ExpandableList(
            moreLabel: 'relevés plus anciens',
            children: [
              for (final p in points)
                _PricePointRow(
                  store: p.store,
                  point: p.point,
                  onTap: onEditPricePoint == null ? null : () => onEditPricePoint!(p.point),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Une courbe par magasin
class _PriceChart extends StatelessWidget {
  final ProductAnalysisResult analysis;

  const _PriceChart({required this.analysis});

  static const _colors = [AppTheme.primary, AppTheme.secondary, AppTheme.accent, Colors.green, Colors.orange, Colors.pink];

  @override
  Widget build(BuildContext context) {
    var index = 0;
    final series = <CartesianSeries>[
      for (final entry in analysis.priceHistoryByStore.entries)
        () {
          final color = _colors[index++ % _colors.length];
          return LineSeries<PricePoint, DateTime>(
            name: entry.key,
            dataSource: entry.value.sortedByDate().pricePoints,
            xValueMapper: (point, _) => point.date,
            yValueMapper: (point, _) => point.price,
            color: color,
            width: 2,
            markerSettings: MarkerSettings(isVisible: true, borderWidth: 1, borderColor: color),
          );
        }(),
    ];
    return Container(
      decoration: AppTheme.glassmorphism(),
      padding: const EdgeInsets.all(12),
      height: 220,
      child: SfCartesianChart(
        legend: Legend(
          isVisible: analysis.priceHistoryByStore.length > 1,
          position: LegendPosition.bottom,
          textStyle: const TextStyle(color: AppTheme.textSecondary, fontSize: 10),
        ),
        // Axe du temps commun à tous les magasins (dates dans l'ordre)
        primaryXAxis: DateTimeAxis(
          dateFormat: DateFormat('d/M'),
          labelStyle: const TextStyle(color: AppTheme.textSecondary, fontSize: 9),
          axisLine: const AxisLine(color: AppTheme.surfaceLight, width: 1),
          majorGridLines: const MajorGridLines(color: AppTheme.surfaceLight, width: 1),
        ),
        primaryYAxis: NumericAxis(
          labelStyle: const TextStyle(color: AppTheme.textSecondary, fontSize: 9),
          axisLine: const AxisLine(color: AppTheme.surfaceLight, width: 1),
          majorGridLines: const MajorGridLines(color: AppTheme.surfaceLight, width: 1),
          numberFormat: NumberFormat.currency(locale: 'fr_FR', symbol: '€', decimalDigits: 2),
        ),
        series: series,
      ),
    );
  }
}

/// Un relevé : date, magasin, prix (et prix au kg / L), à corriger d'un tap
class _PricePointRow extends StatelessWidget {
  final String store;
  final PricePoint point;
  final VoidCallback? onTap;

  const _PricePointRow({required this.store, required this.point, this.onTap});

  @override
  Widget build(BuildContext context) {
    final date = point.date;
    final unitPrice = point.unitPrice;
    final count = point.articleCount;
    return InkWell(
      key: ValueKey('price_point_${point.articleId}'),
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            SizedBox(
              width: 74,
              child: Text(
                '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}',
                style: const TextStyle(color: AppTheme.textMuted, fontSize: 12),
              ),
            ),
            Expanded(
              child: Text(
                store,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: AppTheme.textPrimary, fontWeight: FontWeight.w600),
              ),
            ),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(
                  formatEuros(point.price),
                  style: const TextStyle(color: AppTheme.primary, fontWeight: FontWeight.w800),
                ),
                if (unitPrice != null)
                  Text(unitPrice.format(), style: const TextStyle(color: AppTheme.textMuted, fontSize: 11)),
                // Ligne de ticket : ce qui a été payé, comme dans la correction
                if (count != 1)
                  Text(
                    '${formatAmount(count).replaceAll('.', ',')} pour ${formatEuros(point.paidPrice)}',
                    style: const TextStyle(color: AppTheme.textMuted, fontSize: 11),
                  ),
              ],
            ),
            if (onTap != null) ...[
              const SizedBox(width: 4),
              const Icon(Icons.edit_outlined, color: AppTheme.accent, size: 18),
            ],
          ],
        ),
      ),
    );
  }
}
