import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/debts/domain/payoff_strategy.dart';
import 'package:guaca/features/debts/presentation/debt_format.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:guaca/features/reports/presentation/reports_providers.dart';

/// Curva de burndown: cómo baja tu deuda total mes a mes siguiendo el plan
/// recomendado (avalancha, pagando los mínimos + rollover). `null` si no hay
/// deudas → el screen no muestra la tarjeta.
class DebtBurndownCard extends ConsumerWidget {
  const DebtBurndownCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final plan = ref.watch(debtBurndownProvider);
    if (plan == null) return const SizedBox.shrink();
    final settings = ref.watch(planSettingsProvider);
    final stratLabel = settings.strategy.label.toLowerCase();
    final planLabel = settings.extra > 0
        ? '$stratLabel, +${Money(settings.extra).format()}/mes'
        : 'solo mínimos, $stratLabel';

    // Serie degenerada (sin deuda pendiente / se salda "hoy"): un solo punto
    // haría un LineChart raro y un copy "Quedas libre en ya". Mostramos un
    // mensaje en su lugar (N31).
    final degenerate = plan.feasible &&
        (plan.totalMonths == null ||
            plan.totalMonths! <= 0 ||
            plan.balanceByMonth.length < 2);
    final showChart = plan.feasible && !degenerate;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Camino para salir de deudas',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              degenerate
                  ? 'No tienes deuda pendiente en el plan. ¡Vas al día!'
                  : plan.feasible
                      ? 'Hoy debes ${Money(plan.balanceByMonth.first).format()}. '
                            'Quedas libre en ${formatMonths(plan.totalMonths!)} · '
                            '${freeDateLabel(plan.totalMonths!)} ($planLabel).'
                      : 'A este ritmo ($planLabel) la deuda no se acaba. Sube tu '
                            'pago extra en el plan para verla bajar.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (showChart) ...[
              const SizedBox(height: 16),
              // Resumen textual para TalkBack (convención del repo: todo
              // fl_chart va envuelto en Semantics con las cifras; este era el
              // único sin él — auditoría final L28). excludeSemantics silencia
              // el ruido interno del gráfico y el rótulo "meses" suelto.
              Semantics(
                label: _chartSemanticsLabel(plan),
                excludeSemantics: true,
                child: Column(
                  children: [
                    SizedBox(height: 200, child: _BurndownChart(plan: plan)),
                    const SizedBox(height: 4),
                    Center(
                      child: Text(
                        'meses',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Resumen textual de la curva para el lector de pantalla: inicio, punto
  /// medio y final, con las cifras que el tooltip táctil (inaccesible) muestra.
  static String _chartSemanticsLabel(StrategyPlan plan) {
    final serie = plan.balanceByMonth;
    final mid = serie.length ~/ 2;
    return 'Curva de la deuda: empieza en ${Money(serie.first).format()}, '
        'va en ${Money(serie[mid]).format()} a mitad del plan (mes $mid) '
        'y llega a cero en el mes ${plan.totalMonths}. Eje horizontal en meses.';
  }
}

class _BurndownChart extends StatelessWidget {
  final StrategyPlan plan;
  const _BurndownChart({required this.plan});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.primary;
    final series = plan.balanceByMonth;
    final maxX = (series.length - 1).toDouble();
    final maxY = series.first.toDouble();
    // Etiquetas del eje X cada ~1/4 del plazo (evita amontonarlas).
    final step = (series.length / 4).ceil().clamp(1, series.length);

    return LineChart(
      LineChartData(
        minX: 0,
        maxX: maxX,
        minY: 0,
        maxY: maxY == 0 ? 1 : maxY * 1.05,
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipItems: (spots) => [
              for (final s in spots)
                LineTooltipItem(
                  Money(s.y.round()).format(),
                  TextStyle(
                    color: theme.colorScheme.onInverseSurface,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
            ],
          ),
        ),
        gridData: const FlGridData(show: false),
        borderData: FlBorderData(show: false),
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
              interval: step.toDouble(),
              reservedSize: 24,
              getTitlesWidget: (value, meta) {
                final m = value.round();
                if (m % step != 0 && m != series.length - 1) {
                  return const SizedBox();
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('$m', style: theme.textTheme.bodySmall),
                );
              },
            ),
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: [
              for (var i = 0; i < series.length; i++)
                FlSpot(i.toDouble(), series[i].toDouble()),
            ],
            isCurved: true,
            color: color,
            barWidth: 3,
            dotData: const FlDotData(show: false),
            belowBarData: BarAreaData(
              show: true,
              color: color.withValues(alpha: 0.15),
            ),
          ),
        ],
      ),
    );
  }
}
