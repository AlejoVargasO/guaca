import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/theme/app_colors.dart';
import 'package:guaca/features/reports/domain/net_worth_trend.dart';
import 'package:guaca/features/reports/presentation/reports_providers.dart';

/// Tarjeta de **patrimonio neto en el tiempo** (N36/N37 Etapa 4): la curva de tu
/// patrimonio (activos − deudas) mes a mes, a partir de los snapshots guardados.
/// Con un solo punto invita a volver; con ≥ 2 pinta la tendencia (admite negativos).
class NetWorthCard extends ConsumerWidget {
  const NetWorthCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final snaps =
        ref.watch(netWorthSnapshotsProvider).value ?? const <NetWorthSnapshot>[];
    if (snaps.isEmpty) return const SizedBox.shrink();

    final trend = NetWorthTrend([for (final s in snaps) s.netWorth]);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Tu patrimonio en el tiempo',
                style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text(Money(trend.current).format(),
                    style: theme.textTheme.headlineSmall
                        ?.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(width: 8),
                if (trend.monthDelta != null)
                  _DeltaChip(delta: trend.monthDelta!),
              ],
            ),
            if (!trend.hasTrend) ...[
              const SizedBox(height: 8),
              Text(
                'Tu patrimonio se irá dibujando mes a mes. Vuelve el próximo mes '
                'para ver si vas subiendo.',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ] else ...[
              const SizedBox(height: 16),
              Semantics(
                label: _semanticsLabel(snaps, trend),
                excludeSemantics: true,
                child: SizedBox(
                    height: 200, child: _NetWorthChart(snaps: snaps, trend: trend)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _semanticsLabel(List<NetWorthSnapshot> snaps, NetWorthTrend trend) {
    final delta = trend.monthDelta ?? 0;
    final dir = delta > 0
        ? 'subió ${Money(delta).format()}'
        : delta < 0
            ? 'bajó ${Money(-delta).format()}'
            : 'sin cambio';
    return 'Patrimonio neto: hoy ${Money(trend.current).format()}, '
        '$dir frente al mes pasado. Tendencia de ${snaps.length} meses.';
  }
}

class _DeltaChip extends StatelessWidget {
  final int delta;
  const _DeltaChip({required this.delta});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    // Subir el patrimonio es bueno (verde), bajarlo es alerta (rojo), sin importar
    // el signo del patrimonio en sí. Color + ícono + texto (no solo color).
    final (color, icon, text) = delta > 0
        ? (
            dark ? const Color(0xFF81C784) : AppColors.income,
            Icons.arrow_upward,
            '+${Money(delta).format()} este mes'
          )
        : delta < 0
            ? (
                dark ? const Color(0xFFEF9A9A) : AppColors.expense,
                Icons.arrow_downward,
                '−${Money(-delta).format()} este mes'
              )
            : (
                theme.colorScheme.onSurfaceVariant,
                Icons.remove,
                'igual que el mes pasado'
              );
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: color),
        const SizedBox(width: 2),
        Flexible(
          child: Text(text,
              style: theme.textTheme.labelMedium
                  ?.copyWith(color: color, fontWeight: FontWeight.w700)),
        ),
      ],
    );
  }
}

class _NetWorthChart extends StatelessWidget {
  final List<NetWorthSnapshot> snaps;
  final NetWorthTrend trend;
  const _NetWorthChart({required this.snaps, required this.trend});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.primary;
    final fmt = DateFormat('MMM', 'es');
    final maxX = (snaps.length - 1).toDouble();
    // Una etiqueta cada ~1/4 del rango, para no amontonarlas.
    final step = (snaps.length / 4).ceil().clamp(1, snaps.length);
    final hasNegative = trend.minValue < 0;

    return LineChart(
      LineChartData(
        minX: 0,
        maxX: maxX,
        minY: trend.chartMinY,
        maxY: trend.chartMaxY,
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
        // Línea base en 0 cuando hay patrimonio negativo, para ver el cruce.
        extraLinesData: hasNegative
            ? ExtraLinesData(horizontalLines: [
                HorizontalLine(
                  y: 0,
                  color: theme.colorScheme.outlineVariant,
                  strokeWidth: 1,
                  dashArray: [4, 4],
                ),
              ])
            : const ExtraLinesData(),
        gridData: const FlGridData(show: false),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          leftTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          rightTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          topTitles:
              const AxisTitles(sideTitles: SideTitles(showTitles: false)),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              interval: step.toDouble(),
              reservedSize: 24,
              getTitlesWidget: (value, meta) {
                final i = value.round();
                if (i % step != 0 && i != snaps.length - 1) {
                  return const SizedBox();
                }
                if (i < 0 || i >= snaps.length) return const SizedBox();
                return Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(fmt.format(snaps[i].month),
                      style: theme.textTheme.bodySmall),
                );
              },
            ),
          ),
        ),
        lineBarsData: [
          LineChartBarData(
            spots: [
              for (var i = 0; i < snaps.length; i++)
                FlSpot(i.toDouble(), snaps[i].netWorth.toDouble()),
            ],
            isCurved: true,
            color: color,
            barWidth: 3,
            dotData: const FlDotData(show: false),
            belowBarData:
                BarAreaData(show: true, color: color.withValues(alpha: 0.15)),
          ),
        ],
      ),
    );
  }
}
