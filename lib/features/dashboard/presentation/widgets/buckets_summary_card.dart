import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/features/reports/domain/bucket_breakdown.dart';
import 'package:guaca/features/reports/presentation/bucket_format.dart';
import 'package:guaca/features/reports/presentation/reports_providers.dart';

/// Resumen "de un vistazo" del 50/30/20 del mes en el Inicio: el % real de cada
/// cubo frente a lo recomendado. Lleva a Reportes para el detalle. Siempre
/// visible (aun sin datos) para ser descubrible y servir de ancla al tour.
class BucketsSummaryCard extends ConsumerWidget {
  final DateTime month;
  final VoidCallback onSeeAll;

  const BucketsSummaryCard({
    super.key,
    required this.month,
    required this.onSeeAll,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final report = ref.watch(bucketReportProvider(month)).value;
    final hasData = report != null && report.hasIncome && !report.isEmpty;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Tu 50/30/20', style: theme.textTheme.titleMedium),
                TextButton(onPressed: onSeeAll, child: const Text('Ver')),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 4, right: 8),
              child: !hasData
                  ? Text(
                      'Mira cómo repartes tu plata entre necesidades, gustos y '
                      'ahorro. Clasifica tus gastos y registra tu ingreso para verlo.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                  : _MiniBuckets(report: report),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniBuckets extends StatelessWidget {
  final BucketReport report;
  const _MiniBuckets({required this.report});

  @override
  Widget build(BuildContext context) {
    // Resumen textual para lectores de pantalla (la fila de mini-cubos por sí
    // sola no transmite el nivel ni la comparación con lo recomendado).
    final summary = StringBuffer('Tu 50/30/20 este mes. ');
    for (final s in report.slices) {
      final pct = ((s.actualFraction ?? 0) * 100).round();
      final rec = (s.recommendedFraction * 100).round();
      summary.write(
        '${s.bucket.label}: $pct por ciento, recomendado $rec por ciento. ',
      );
    }

    final slices = report.slices;
    return Semantics(
      label: summary.toString(),
      child: Row(
        children: [
          for (var i = 0; i < slices.length; i++)
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(left: i == 0 ? 0 : 12),
                child: _MiniBucket(slice: slices[i]),
              ),
            ),
        ],
      ),
    );
  }
}

class _MiniBucket extends StatelessWidget {
  final BucketSlice slice;
  const _MiniBucket({required this.slice});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = slice.level.colorFor(theme.brightness);
    final pct = ((slice.actualFraction ?? 0) * 100).round();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          slice.bucket.label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 2),
        // Ícono del nivel + % (el estado no depende solo del color: regla §93).
        Row(
          children: [
            Icon(slice.level.icon, size: 14, color: color),
            const SizedBox(width: 4),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  '$pct%',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: color,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: slice.progress ?? 0,
            minHeight: 5,
            color: color,
            backgroundColor: theme.colorScheme.surfaceContainerHighest,
          ),
        ),
      ],
    );
  }
}
