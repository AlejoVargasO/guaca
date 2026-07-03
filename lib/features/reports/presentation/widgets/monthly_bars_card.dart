import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/theme/app_colors.dart';
import 'package:guaca/features/reports/presentation/reports_providers.dart';

/// Barras de los últimos 6 meses: ingresos (verde) vs gastos (rojo). Eje
/// vertical oculto (cifras grandes) — el monto exacto sale al tocar una barra.
class MonthlyBarsCard extends ConsumerWidget {
  const MonthlyBarsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final window = ref.watch(barsWindowProvider);
    final flows = ref.watch(monthlyFlowProvider(window));
    // Primer frame en frío: sin esto, las barras salían en 0 y "saltaban" al
    // llegar los datos (cosmético diferido de Fase 6).
    final loading = ref.watch(monthlyFlowLoadingProvider(window));

    final maxValue = flows.fold<int>(
      0,
      (m, f) => [m, f.income, f.expense].reduce((a, b) => a > b ? a : b),
    );
    final maxY = maxValue == 0 ? 1.0 : maxValue * 1.2;
    final empty = maxValue == 0;

    final income = theme.brightness == Brightness.dark
        ? const Color(0xFF81C784)
        : AppColors.income;
    final expense = theme.brightness == Brightness.dark
        ? const Color(0xFFEF9A9A)
        : AppColors.expense;

    // Resumen textual para lectores de pantalla (el monto exacto, de lo
    // contrario, solo sale al tocar la barra). Informe §93. Incluye el neto.
    final summary =
        StringBuffer('Ingresos y gastos de los últimos $window meses. ');
    for (final f in flows) {
      summary.write(
        '${_monthFull(f.month)}: ingresos ${Money(f.income).format()}, '
        'gastos ${Money(f.expense).format()}, neto ${Money(f.net).format()}. ',
      );
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Ingresos y gastos · últimos $window meses',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                SegmentedButton<int>(
                  style: const ButtonStyle(visualDensity: VisualDensity.compact),
                  segments: const [
                    ButtonSegment(value: 6, label: Text('6m')),
                    ButtonSegment(value: 12, label: Text('12m')),
                  ],
                  selected: {window},
                  onSelectionChanged: (s) =>
                      ref.read(barsWindowProvider.notifier).set(s.first),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (loading)
              const SizedBox(
                height: 200,
                child: Center(child: CircularProgressIndicator()),
              )
            else if (empty)
              SizedBox(
                height: 200,
                child: Center(
                  child: Text(
                    'Sin movimientos en los últimos $window meses',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              )
            else
            Semantics(
              label: summary.toString(),
              child: SizedBox(
                height: 200,
                child: BarChart(
                  BarChartData(
                    alignment: BarChartAlignment.spaceAround,
                    maxY: maxY,
                    barTouchData: BarTouchData(
                      touchTooltipData: BarTouchTooltipData(
                        getTooltipItem: (group, _, rod, _) => BarTooltipItem(
                          Money(rod.toY.round()).format(),
                          TextStyle(
                            color: theme.colorScheme.onInverseSurface,
                            fontWeight: FontWeight.w600,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ),
                    titlesData: FlTitlesData(
                      leftTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      rightTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 28,
                          getTitlesWidget: (value, meta) {
                            final i = value.toInt();
                            if (i < 0 || i >= flows.length) {
                              return const SizedBox();
                            }
                            return Padding(
                              padding: const EdgeInsets.only(top: 6),
                              child: Text(
                                _monthAbbrev(flows[i].month),
                                style: theme.textTheme.bodySmall,
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    gridData: const FlGridData(show: false),
                    borderData: FlBorderData(show: false),
                    barGroups: [
                      for (var i = 0; i < flows.length; i++)
                        BarChartGroupData(
                          x: i,
                          barsSpace: 4,
                          barRods: [
                            BarChartRodData(
                              toY: flows[i].income.toDouble(),
                              color: income,
                              width: 10,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(3),
                              ),
                            ),
                            BarChartRodData(
                              toY: flows[i].expense.toDouble(),
                              color: expense,
                              width: 10,
                              borderRadius: const BorderRadius.vertical(
                                top: Radius.circular(3),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _LegendDot(color: income, label: 'Ingresos'),
                const SizedBox(width: 20),
                _LegendDot(color: expense, label: 'Gastos'),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// "ene", "feb"… (sin punto, capitalizado) a partir del mes.
  static String _monthAbbrev(DateTime month) {
    final raw = DateFormat('MMM', 'es').format(month).replaceAll('.', '');
    return raw.isEmpty ? raw : raw[0].toUpperCase() + raw.substring(1);
  }

  /// "Enero", "Febrero"… (mes completo capitalizado) para el resumen accesible.
  static String _monthFull(DateTime month) {
    final raw = DateFormat('MMMM', 'es').format(month);
    return raw.isEmpty ? raw : raw[0].toUpperCase() + raw.substring(1);
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;
  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 12,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(label, style: theme.textTheme.bodySmall),
      ],
    );
  }
}
