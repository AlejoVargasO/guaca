import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/database_provider.dart';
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

/// Movimientos de un mes dado (con categoría y cuenta). Es `.family` por mes:
/// Riverpod cachea **una sola** suscripción Drift por (año, mes) —dos `DateTime`
/// del mismo mes son iguales—, así que el Dashboard y la pantalla de Movimientos
/// comparten el stream del mes en curso en vez de abrir dos consultas idénticas.
///
/// Es `autoDispose`: solo siguen vivos los meses que alguien observa (el mes en
/// curso, que mira el Dashboard, y el mes seleccionado en Movimientos). Al
/// navegar a otro mes, el anterior se libera en vez de acumular streams.
final monthTransactionsProvider =
    StreamProvider.autoDispose.family<List<TransactionView>, DateTime>(
        (ref, month) {
  return ref
      .watch(transactionRepositoryProvider)
      .watchMonth(month.year, month.month);
});

/// Movimientos del mes seleccionado en la pestaña Movimientos. Lee del family
/// para compartir la suscripción cuando coincide con el mes en curso.
final transactionsProvider =
    Provider<AsyncValue<List<TransactionView>>>((ref) {
  final month = ref.watch(selectedMonthProvider);
  return ref.watch(monthTransactionsProvider(month));
});

/// Totales del mes (ingresos, gastos, neto), derivados de los movimientos.
final monthSummaryProvider = Provider<MonthSummary>((ref) {
  final views =
      ref.watch(transactionsProvider).value ?? const <TransactionView>[];
  return MonthSummary.fromViews(views);
});
