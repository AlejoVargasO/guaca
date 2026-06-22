import 'package:guaca/core/money/money.dart';

/// Totales de un mes: ingresos, gastos y el flujo neto (ingresos − gastos).
class MonthSummary {
  final Money income;
  final Money expense;

  const MonthSummary({required this.income, required this.expense});

  Money get net => income - expense;

  static const MonthSummary empty =
      MonthSummary(income: Money.zero, expense: Money.zero);
}
