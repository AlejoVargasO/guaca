import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/database_provider.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/transactions/data/transaction_repository.dart';
import 'package:guaca/features/transactions/data/transaction_view.dart';
import 'package:guaca/features/transactions/domain/month_summary.dart';

final transactionRepositoryProvider = Provider<TransactionRepository>((ref) {
  return TransactionRepository(ref.watch(databaseProvider));
});

/// Mes seleccionado para ver los movimientos (primer día del mes). Empieza en
/// el mes actual; se puede navegar con anterior/siguiente.
class SelectedMonth extends Notifier<DateTime> {
  /// `true` cuando el usuario navegó a un mes distinto del actual. Si está en
  /// `false` (sigue "este mes"), al cruzar el fin de mes en segundo plano se
  /// salta solo al mes nuevo (ver [syncToCurrentMonthIfAuto]).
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

  /// Avanza un mes, pero **no más allá del mes en curso**: en una app de
  /// finanzas no hay movimientos en el futuro (coherente con Reportes).
  void next() {
    final candidate = DateTime(state.year, state.month + 1);
    final now = DateTime.now();
    final current = DateTime(now.year, now.month);
    if (!candidate.isAfter(current)) {
      state = candidate;
      _pinned = candidate != current; // si volvió al mes actual, vuelve a "auto"
    }
  }

  /// En resume tras cruzar el fin de mes: si el usuario no había navegado a otro
  /// mes, salta al mes en curso para no quedarse mostrando el mes viejo.
  void syncToCurrentMonthIfAuto() {
    if (_pinned) return;
    final now = DateTime.now();
    state = DateTime(now.year, now.month);
  }
}

/// ¿El mes [m] es anterior al mes en curso? (para habilitar la flecha "›").
bool isBeforeCurrentMonth(DateTime m) {
  final now = DateTime.now();
  return m.isBefore(DateTime(now.year, now.month));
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

/// Lo último que el usuario usó al registrar un movimiento, para precargar el
/// formulario y que la captura sea casi de un toque (defaults inteligentes).
/// Vive en memoria durante la sesión (suficiente para "registrar varios gastos
/// seguidos de la misma categoría").
class EntryDefaults {
  final TransactionType type;
  final int? accountId;
  final int? categoryId;
  const EntryDefaults({
    this.type = TransactionType.expense,
    this.accountId,
    this.categoryId,
  });
}

class LastEntryDefaults extends Notifier<EntryDefaults> {
  @override
  EntryDefaults build() => const EntryDefaults();

  void remember({
    required TransactionType type,
    required int accountId,
    int? categoryId,
  }) =>
      state = EntryDefaults(
        type: type,
        accountId: accountId,
        categoryId: categoryId,
      );
}

final lastEntryDefaultsProvider =
    NotifierProvider<LastEntryDefaults, EntryDefaults>(LastEntryDefaults.new);
