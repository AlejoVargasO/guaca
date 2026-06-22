import 'package:flutter/material.dart';
import 'package:guaca/core/theme/app_colors.dart';
import 'package:guaca/core/widgets/labeled_figure.dart';
import 'package:guaca/features/transactions/domain/month_summary.dart';

/// Fila de tres cifras de un mes: **Ingresos / Gastos / Neto**.
///
/// Reglas de la casa que aplica (informe §93 "no depender solo de rojo/verde"):
/// - Cada cifra lleva un **signo explícito** (+ o −), una señal no cromática que
///   se entiende aunque no se distinga el color (daltonismo, brillo bajo).
/// - El signo lo ponemos nosotros con el guion Unicode "−" (U+2212) y siempre
///   formateamos el valor absoluto, para no mezclar el guion ASCII que mete
///   `intl` en los negativos. Así el glifo es consistente con el resto de la app.
/// - El **neto en cero** se pinta neutro (ni ganancia ni pérdida).
///
/// Cada cifra es un [LabeledFigure] compartido (mismo que el encabezado de
/// Presupuesto). Lo usan el Dashboard (tarjeta de flujo) y la pantalla de
/// Movimientos (resumen del mes), para que nunca se desincronicen.
class FlowFigures extends StatelessWidget {
  final MonthSummary summary;

  const FlowFigures({super.key, required this.summary});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final net = summary.net;
    final income = AppColors.incomeFor(theme.brightness);
    final expense = AppColors.expenseFor(theme.brightness);

    // Color y signo del neto: positivo = ingreso, negativo = gasto, cero = neutro.
    final (Color netColor, String netSign) = switch (net) {
      _ when net.isPositive => (income, '+'),
      _ when net.isNegative => (expense, '−'),
      _ => (theme.colorScheme.onSurfaceVariant, ''),
    };

    return Row(
      children: [
        LabeledFigure(
          label: 'Ingresos',
          text: '+ ${summary.income.format()}',
          color: income,
        ),
        LabeledFigure(
          label: 'Gastos',
          text: '− ${summary.expense.format()}',
          color: expense,
        ),
        LabeledFigure(
          label: 'Neto',
          text: netSign.isEmpty
              ? net.abs.format()
              : '$netSign ${net.abs.format()}',
          color: netColor,
        ),
      ],
    );
  }
}
