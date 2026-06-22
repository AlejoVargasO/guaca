import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/features/budgets/domain/budget_status.dart';
import 'package:guaca/features/budgets/presentation/budget_providers.dart';
import 'package:guaca/features/transactions/data/transaction_view.dart';
import 'package:guaca/features/transactions/domain/month_summary.dart';
import 'package:guaca/features/transactions/presentation/transaction_providers.dart';

/// Primer día del mes **en curso**. El Dashboard siempre muestra "este mes",
/// independiente del mes que el usuario esté navegando en la pestaña Movimientos
/// (que usa su propio `selectedMonthProvider`).
///
/// Se calcula al leerse y queda cacheado; el Dashboard lo invalida al volver a
/// primer plano (ver DashboardScreen) para que, si la app cruzó el fin de mes
/// abierta en segundo plano, "este mes" no se quede en el mes anterior.
final currentMonthProvider = Provider<DateTime>((ref) {
  final now = DateTime.now();
  return DateTime(now.year, now.month);
});

/// Movimientos del mes en curso (con categoría y cuenta). Lee del family por mes
/// de `transaction_providers`, así comparte la suscripción Drift con la pestaña
/// Movimientos cuando ambos miran el mes actual.
final currentMonthTransactionsProvider =
    Provider<AsyncValue<List<TransactionView>>>((ref) {
  final month = ref.watch(currentMonthProvider);
  return ref.watch(monthTransactionsProvider(month));
});

/// Totales del mes en curso (ingresos, gastos, neto) para la línea de apoyo del
/// número héroe y la tarjeta de flujo. Derivado, se recalcula solo.
///
/// Degrada a `MonthSummary.empty` mientras carga o si la consulta falla. Es
/// deliberado: es una app local-first sobre una sola base Drift que ya está
/// "gateada" por accountsProvider en la pantalla; un fallo solo de movimientos
/// es muy improbable y un mes sin datos es un estado válido y calmado.
final currentMonthSummaryProvider = Provider<MonthSummary>((ref) {
  final views = ref.watch(currentMonthTransactionsProvider).value ??
      const <TransactionView>[];
  return MonthSummary.fromViews(views);
});

/// Los últimos movimientos (de cualquier mes) para el feed corto del Dashboard.
final recentTransactionsProvider =
    StreamProvider<List<TransactionView>>((ref) {
  return ref.watch(transactionRepositoryProvider).watchRecent(limit: 5);
});

/// Resumen de presupuestos del mes en curso para la tarjeta del Dashboard: el
/// caso más crítico y cuántas categorías están en alerta. `null` si el usuario
/// no ha fijado ningún presupuesto este mes (entonces no mostramos la tarjeta).
final budgetHighlightProvider = Provider<BudgetHighlight?>((ref) {
  final month = ref.watch(currentMonthProvider);
  final statuses = ref.watch(budgetStatusesProvider(month)).value ??
      const <BudgetStatus>[];
  if (statuses.isEmpty) return null;
  final sorted = [...statuses]..sort((a, b) => b.fraction.compareTo(a.fraction));
  final alertCount = statuses
      .where((s) => s.level == BudgetLevel.danger || s.level == BudgetLevel.over)
      .length;
  return BudgetHighlight(worst: sorted.first, alertCount: alertCount);
});
