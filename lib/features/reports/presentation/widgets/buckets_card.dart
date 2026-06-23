import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/widgets/friendly_error_view.dart';
import 'package:guaca/features/reports/domain/bucket_breakdown.dart';
import 'package:guaca/features/reports/presentation/bucket_format.dart';
import 'package:guaca/features/reports/presentation/reports_providers.dart';

/// Tarjeta de Reportes con los tres cubos 50/30/20 del mes: cuánto va en
/// necesidades, gustos y ahorro, comparado con lo recomendado por el preset.
/// La barra llena = "en tu meta"; el color es calmado (verde/ámbar, sin rojo).
class BucketsCard extends ConsumerWidget {
  const BucketsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final month = ref.watch(reportMonthProvider);
    final reportAsync = ref.watch(bucketReportProvider(month));
    final preset =
        ref.watch(bucketPresetProvider).value ?? BucketPreset.fiftyThirtyTwenty;

    final monthLabel = MaterialLocalizations.of(context).formatMonthYear(month);
    final now = DateTime.now();
    final atCurrentMonth = !month.isBefore(DateTime(now.year, now.month));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Tu 50/30/20', style: theme.textTheme.titleMedium),
                ),
                Text(
                  'Modelo ${preset.label}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  tooltip: 'Mes anterior',
                  onPressed: ref.read(reportMonthProvider.notifier).previous,
                  icon: const Icon(Icons.chevron_left),
                ),
                Text(monthLabel, style: theme.textTheme.titleSmall),
                IconButton(
                  tooltip: 'Mes siguiente',
                  onPressed: atCurrentMonth
                      ? null
                      : ref.read(reportMonthProvider.notifier).next,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            const SizedBox(height: 8),
            reportAsync.when(
              loading: () => const SizedBox(
                height: 180,
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (_, _) =>
                  const SizedBox(height: 180, child: FriendlyErrorView()),
              data: (report) => _BucketsContent(report: report),
            ),
          ],
        ),
      ),
    );
  }
}

class _BucketsContent extends StatelessWidget {
  final BucketReport report;
  const _BucketsContent({required this.report});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    if (!report.hasIncome) {
      return _Hint(
        icon: Icons.savings_outlined,
        text: report.isEmpty
            ? 'Registra tu ingreso mensual (en Ajustes) y clasifica tus gastos '
                'para ver cómo repartes tu plata.'
            : 'Para ver tus porcentajes, registra tu ingreso mensual en Ajustes.',
      );
    }

    // Resumen textual para lectores de pantalla (no depender solo de las barras).
    final summary = StringBuffer('Reparto de tu ingreso este mes. ');
    for (final s in report.slices) {
      final pct = ((s.actualFraction ?? 0) * 100).round();
      final rec = (s.recommendedFraction * 100).round();
      summary.write(
        '${s.bucket.label}: ${Money(s.amount).format()}, $pct por ciento del '
        'ingreso, recomendado $rec por ciento. ',
      );
    }

    return Semantics(
      label: summary.toString(),
      child: Column(
        children: [
          for (final s in report.slices) ...[
            _BucketBar(slice: s),
            const SizedBox(height: 14),
          ],
          if (report.unclassified > 0)
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'Sin clasificar: ${Money(report.unclassified).format()}. '
                'Asígnale un cubo a esas categorías para contarlas.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _BucketBar extends StatelessWidget {
  final BucketSlice slice;
  const _BucketBar({required this.slice});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final level = slice.level;
    final color = level.colorFor(theme.brightness);
    final pct = ((slice.actualFraction ?? 0) * 100).round();
    final recPct = (slice.recommendedFraction * 100).round();
    final recAmount = slice.recommendedAmount ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(level.icon, size: 16, color: color),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                slice.bucket.label,
                style: theme.textTheme.titleSmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(
              '$pct%',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
            Text(
              ' · rec. $recPct%',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: slice.progress ?? 0,
            minHeight: 8,
            color: color,
            backgroundColor: theme.colorScheme.surfaceContainerHighest,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          '${Money(slice.amount).format()} · meta ${Money(recAmount).format()}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _Hint extends StatelessWidget {
  final IconData icon;
  final String text;
  const _Hint({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Row(
        children: [
          Icon(icon, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
