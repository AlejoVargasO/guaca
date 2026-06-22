import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/widgets/friendly_error_view.dart';
import 'package:guaca/features/categories/presentation/category_icons.dart';
import 'package:guaca/features/reports/domain/category_breakdown.dart';
import 'package:guaca/features/reports/presentation/reports_providers.dart';

/// Torta de gastos por categoría del mes seleccionado, con navegador de mes y
/// leyenda (color + ícono + monto + %). Acompaña el gráfico con texto para no
/// depender solo del color (informe §93).
class CategoryPieCard extends ConsumerWidget {
  const CategoryPieCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final month = ref.watch(reportMonthProvider);
    final breakdownAsync = ref.watch(categoryBreakdownProvider);

    // Mismo formato que el resto de la app ("junio de 2026").
    final monthLabel = MaterialLocalizations.of(context).formatMonthYear(month);
    final now = DateTime.now();
    final atCurrentMonth = !month.isBefore(DateTime(now.year, now.month));

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Gastos por categoría', style: theme.textTheme.titleMedium),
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
                  // En el mes en curso no hay "siguiente" con datos.
                  onPressed: atCurrentMonth
                      ? null
                      : ref.read(reportMonthProvider.notifier).next,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
            const SizedBox(height: 8),
            breakdownAsync.when(
              loading: () => const SizedBox(
                height: 200,
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (_, _) =>
                  const SizedBox(height: 200, child: FriendlyErrorView()),
              data: (slices) => slices.isEmpty
                  ? const _EmptyPie()
                  : _PieContent(slices: slices),
            ),
          ],
        ),
      ),
    );
  }
}

class _PieContent extends StatelessWidget {
  final List<CategorySlice> slices;
  const _PieContent({required this.slices});

  @override
  Widget build(BuildContext context) {
    final total = slices.fold<int>(0, (a, s) => a + s.amount);
    // Porcentajes enteros que suman 100 (resto mayor): la leyenda nunca da 99/104.
    final percents =
        largestRemainderPercents([for (final s in slices) s.amount]);
    // Texto del %: una porción real (>0) que redondea a 0 se muestra "<1%".
    String pctLabel(int i) =>
        (slices[i].amount > 0 && percents[i] == 0) ? '<1%' : '${percents[i]}%';

    return Column(
      children: [
        SizedBox(
          height: 200,
          child: PieChart(
            PieChartData(
              sectionsSpace: 2,
              centerSpaceRadius: 48,
              sections: [
                for (var i = 0; i < slices.length; i++)
                  PieChartSectionData(
                    value: slices[i].amount.toDouble(),
                    color: Color(slices[i].color),
                    radius: 56,
                    // Solo rotula el % en las porciones grandes para no saturar.
                    title: total > 0 && slices[i].amount / total >= 0.08
                        ? '${percents[i]}%'
                        : '',
                    titleStyle: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Colors.white,
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < slices.length; i++)
          _LegendRow(slice: slices[i], pctLabel: pctLabel(i)),
      ],
    );
  }
}

class _LegendRow extends StatelessWidget {
  final CategorySlice slice;
  final String pctLabel;
  const _LegendRow({required this.slice, required this.pctLabel});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = Color(slice.color);

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          CircleAvatar(
            radius: 14,
            backgroundColor: color.withValues(alpha: 0.18),
            child: Icon(categoryIcon(slice.iconKey), size: 16, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              slice.name,
              style: theme.textTheme.bodyMedium,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Text(
            pctLabel,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 12),
          Text(
            Money(slice.amount).format(),
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyPie extends StatelessWidget {
  const _EmptyPie();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SizedBox(
      height: 200,
      child: Center(
        child: Text(
          'Sin gastos este mes',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
