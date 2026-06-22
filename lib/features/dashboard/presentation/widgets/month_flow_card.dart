import 'package:flutter/material.dart';
import 'package:guaca/core/theme/app_colors.dart';
import 'package:guaca/features/transactions/domain/month_summary.dart';
import 'package:guaca/features/transactions/presentation/widgets/flow_figures.dart';

/// Tarjeta de **flujo del mes en curso**: ingresos, gastos y neto (vía
/// [FlowFigures]), más una barra proporcional ligera que da el panorama de un
/// vistazo. Es un gráfico simple a propósito: los reportes con `fl_chart` viven
/// en la Fase 6; aquí mandamos el principio "calmado, un vistazo".
class MonthFlowCard extends StatelessWidget {
  /// Primer día del mes que se está resumiendo (para el título).
  final DateTime month;
  final MonthSummary summary;

  const MonthFlowCard({super.key, required this.month, required this.summary});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final monthLabel = MaterialLocalizations.of(context).formatMonthYear(month);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Flujo de $monthLabel', style: theme.textTheme.titleMedium),
            const SizedBox(height: 16),
            FlowFigures(summary: summary),
            const SizedBox(height: 16),
            _FlowBar(summary: summary),
          ],
        ),
      ),
    );
  }
}

/// Barra proporcional ingreso/gasto. Si no hay movimientos, muestra una pista en
/// texto (no una barra vacía y muda). Resuelve la división por cero saltando los
/// segmentos en cero (un `Expanded` necesita flex > 0). Entre los dos segmentos
/// deja un pequeño hueco del color de la tarjeta: una separación **no cromática**
/// para que se distingan aunque el color no se perciba (informe §93).
class _FlowBar extends StatelessWidget {
  final MonthSummary summary;

  const _FlowBar({required this.summary});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inc = summary.income.pesos;
    final exp = summary.expense.pesos;
    final total = inc + exp;

    if (total <= 0) {
      return Text(
        'Aún no hay movimientos este mes.',
        style: theme.textTheme.bodySmall
            ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      );
    }

    return Semantics(
      label: 'Ingresos ${summary.income.format()}, '
          'gastos ${summary.expense.format()}, '
          'neto ${summary.net.format()}',
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SizedBox(
          height: 14,
          child: Row(
            children: [
              if (inc > 0)
                Expanded(
                  flex: inc,
                  child: const ColoredBox(color: AppColors.income),
                ),
              if (inc > 0 && exp > 0) const SizedBox(width: 2),
              if (exp > 0)
                Expanded(
                  flex: exp,
                  child: const ColoredBox(color: AppColors.expense),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
