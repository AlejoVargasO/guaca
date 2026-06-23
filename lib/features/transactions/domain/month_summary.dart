import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/transactions/data/transaction_view.dart';

/// Totales de un mes: ingresos, gastos y el flujo neto (ingresos − gastos).
class MonthSummary {
  final Money income;
  final Money expense;

  const MonthSummary({required this.income, required this.expense});

  Money get net => income - expense;

  static const MonthSummary empty =
      MonthSummary(income: Money.zero, expense: Money.zero);

  /// Suma una lista de movimientos en sus totales de ingreso y gasto. Centraliza
  /// el cálculo para que el resumen del mes y el del Dashboard no lo dupliquen.
  ///
  /// Las **transferencias se excluyen**: mover dinero entre cuentas propias no es
  /// ingreso ni gasto, así que no debe inflar el flujo del mes (por eso se
  /// comparan ambos tipos explícitamente y no con un `else`).
  factory MonthSummary.fromViews(Iterable<TransactionView> views) {
    var income = 0;
    var expense = 0;
    for (final v in views) {
      switch (v.transaction.type) {
        case TransactionType.income:
          income += v.transaction.amount;
        case TransactionType.expense:
          expense += v.transaction.amount;
        case TransactionType.transfer:
          break; // ni ingreso ni gasto: no entra al flujo
      }
    }
    return MonthSummary(income: Money(income), expense: Money(expense));
  }
}
