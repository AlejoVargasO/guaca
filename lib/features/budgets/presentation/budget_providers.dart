import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/database_provider.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/notifications/notification_providers.dart';
import 'package:guaca/features/budgets/data/budget_alert_service.dart';
import 'package:guaca/features/budgets/data/budget_repository.dart';
import 'package:guaca/features/budgets/data/budget_view.dart';
import 'package:guaca/features/budgets/domain/budget_status.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:guaca/features/transactions/data/transaction_view.dart';
import 'package:guaca/features/transactions/presentation/transaction_providers.dart';

final budgetRepositoryProvider = Provider<BudgetRepository>((ref) {
  return BudgetRepository(ref.watch(databaseProvider));
});

/// Servicio que dispara el aviso de presupuesto al cruzar el umbral.
/// Con el bloqueo de app activo, los avisos se redactan sin montos (la bandeja
/// es legible sin pasar el gate — auditoría final L26). Se consulta el ajuste
/// directo del repositorio (no `appLockEnabledProvider.value`, que en frío
/// puede no tener valor justo cuando el motor de recurrencias avisa).
final budgetAlertServiceProvider = Provider<BudgetAlertService>((ref) {
  return BudgetAlertService(
    ref.watch(budgetRepositoryProvider),
    ref.watch(notificationServiceProvider),
    isAppLockEnabled: () =>
        ref.read(settingsRepositoryProvider).watchAppLock().first,
  );
});

/// Mes seleccionado en la pestaña Presupuesto. Es **propio** (no comparte el de
/// Movimientos): antes navegar el mes en una pestaña cambiaba la otra y podías
/// fijar un presupuesto en el mes equivocado (hallazgo H9). Igual que Reportes,
/// cada superficie recuerda su propio mes. No avanza más allá del mes en curso.
class BudgetMonth extends Notifier<DateTime> {
  bool _pinned = false;

  @override
  DateTime build() {
    final now = DateTime.now();
    return DateTime(now.year, now.month);
  }

  void previous() {
    state = DateTime(state.year, state.month - 1);
    _pinned = true;
  }

  void next() {
    final candidate = DateTime(state.year, state.month + 1);
    final now = DateTime.now();
    final current = DateTime(now.year, now.month);
    if (!candidate.isAfter(current)) {
      state = candidate;
      _pinned = candidate != current;
    }
  }

  /// Salta al mes en curso en resume si el usuario no había navegado a otro mes.
  void syncToCurrentMonthIfAuto() {
    if (_pinned) return;
    final now = DateTime.now();
    state = DateTime(now.year, now.month);
  }
}

final budgetMonthProvider =
    NotifierProvider<BudgetMonth, DateTime>(BudgetMonth.new);

/// Presupuestos (con su categoría) de un mes. `family` por mes + `autoDispose`,
/// mismo patrón que `monthTransactionsProvider`.
final monthBudgetsProvider =
    StreamProvider.autoDispose.family<List<BudgetView>, DateTime>((ref, month) {
  return ref
      .watch(budgetRepositoryProvider)
      .watchMonthBudgets(month.year, month.month);
});

/// Gasto por categoría (categoryId → pesos) a partir de los movimientos de un
/// mes: solo gastos (los ingresos no consumen presupuesto), ignora los sin
/// categoría.
Map<int, int> _spentByCategory(List<TransactionView> views) {
  final result = <int, int>{};
  for (final v in views) {
    final t = v.transaction;
    if (t.type != TransactionType.expense || t.categoryId == null) continue;
    result.update(t.categoryId!, (acc) => acc + t.amount,
        ifAbsent: () => t.amount);
  }
  return result;
}

/// Semáforo del mes: combina los presupuestos con el gasto del mes (derivado de
/// `monthTransactionsProvider`, que el Dashboard y Movimientos ya tienen
/// cacheado: cero queries nuevas).
///
/// Propaga loading/error de **cualquiera** de los dos streams: así el semáforo
/// nunca se pinta con un gasto provisional de 0 (todo verde) mientras cargan las
/// transacciones, ni esconde un error de esa consulta. Reactivo a cambios en
/// presupuestos y en transacciones.
final budgetStatusesProvider =
    Provider.autoDispose.family<AsyncValue<List<BudgetStatus>>, DateTime>(
        (ref, month) {
  final budgetsAsync = ref.watch(monthBudgetsProvider(month));
  final txAsync = ref.watch(monthTransactionsProvider(month));

  return budgetsAsync.when(
    loading: () => const AsyncValue.loading(),
    error: AsyncValue.error,
    data: (views) => txAsync.when(
      loading: () => const AsyncValue.loading(),
      error: AsyncValue.error,
      data: (txs) {
        final spent = _spentByCategory(txs);
        return AsyncValue.data([
          for (final v in views)
            BudgetStatus(
              categoryId: v.budget.categoryId,
              categoryName: v.category?.name ?? 'Categoría',
              categoryIcon: v.category?.icon ?? 'otros',
              categoryColor: v.category?.color ?? 0xFF546E7A,
              categoryArchived: v.category?.archived ?? false,
              limit: Money(v.budget.monthlyLimit),
              spent: Money(spent[v.budget.categoryId] ?? 0),
            ),
        ]);
      },
    ),
  );
});
