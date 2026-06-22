import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/database_provider.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/transactions/data/transaction_repository.dart';
import 'package:guaca/features/transactions/data/transaction_view.dart';
import 'package:guaca/features/transactions/domain/month_summary.dart';

final transactionRepositoryProvider = Provider<TransactionRepository>((ref) {
  return TransactionRepository(ref.watch(databaseProvider));
});

/// Mes seleccionado para ver los movimientos (primer día del mes). Empieza en
/// el mes actual; se puede navegar con anterior/siguiente.
class SelectedMonth extends Notifier<DateTime> {
  @override
  DateTime build() {
    final now = DateTime.now();
    return DateTime(now.year, now.month);
  }

  void previous() => state = DateTime(state.year, state.month - 1);
  void next() => state = DateTime(state.year, state.month + 1);
}

final selectedMonthProvider =
    NotifierProvider<SelectedMonth, DateTime>(SelectedMonth.new);

/// Movimientos del mes seleccionado (con categoría y cuenta).
final transactionsProvider = StreamProvider<List<TransactionView>>((ref) {
  final month = ref.watch(selectedMonthProvider);
  return ref
      .watch(transactionRepositoryProvider)
      .watchMonth(month.year, month.month);
});

/// Totales del mes (ingresos, gastos, neto), derivados de los movimientos.
final monthSummaryProvider = Provider<MonthSummary>((ref) {
  final views =
      ref.watch(transactionsProvider).value ?? const <TransactionView>[];
  var income = 0;
  var expense = 0;
  for (final v in views) {
    if (v.transaction.type == TransactionType.income) {
      income += v.transaction.amount;
    } else {
      expense += v.transaction.amount;
    }
  }
  return MonthSummary(income: Money(income), expense: Money(expense));
});
