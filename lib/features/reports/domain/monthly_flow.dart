/// Flujo de un mes: ingresos y gastos totales (en pesos enteros). Alimenta el
/// gráfico de barras de los últimos meses.
class MonthlyFlow {
  final DateTime month; // primer día del mes
  final int income;
  final int expense;

  const MonthlyFlow({
    required this.month,
    required this.income,
    required this.expense,
  });

  int get net => income - expense;
}
