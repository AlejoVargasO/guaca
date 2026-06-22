import 'package:flutter/material.dart';
import 'package:guaca/core/theme/app_colors.dart';
import 'package:guaca/features/budgets/domain/budget_status.dart';

/// Presentación del nivel del semáforo: color, ícono y texto.
///
/// Nunca dependemos SOLO del color (informe §93): la UI acompaña el color con el
/// ícono y el texto de [label]. Además, el color del semáforo se usa en
/// elementos **no textuales** (ícono y barra) y se ajusta al brillo del tema,
/// porque los colores fijos de marca no alcanzan el contraste necesario en claro
/// y oscuro a la vez (p. ej. el dorado sobre fondo claro). El texto de las
/// etiquetas va en `onSurface` para garantizar legibilidad.
extension BudgetLevelX on BudgetLevel {
  /// Color del semáforo legible (contraste ≥ 3:1 para gráficos no textuales)
  /// sobre el fondo de tarjeta, según el brillo del tema.
  Color colorFor(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    return switch (this) {
      BudgetLevel.ok =>
        dark ? const Color(0xFF81C784) : AppColors.income,
      BudgetLevel.warning =>
        dark ? AppColors.warning : const Color(0xFFC77800),
      BudgetLevel.danger || BudgetLevel.over =>
        dark ? const Color(0xFFEF9A9A) : AppColors.expense,
    };
  }

  IconData get icon => switch (this) {
        BudgetLevel.ok => Icons.check_circle_outline,
        BudgetLevel.warning => Icons.error_outline,
        BudgetLevel.danger => Icons.warning_amber_rounded,
        BudgetLevel.over => Icons.report_problem_outlined,
      };

  String get label => switch (this) {
        BudgetLevel.ok => 'Vas bien',
        BudgetLevel.warning => 'Atención',
        BudgetLevel.danger => 'Casi al tope',
        BudgetLevel.over => 'Te pasaste',
      };
}
