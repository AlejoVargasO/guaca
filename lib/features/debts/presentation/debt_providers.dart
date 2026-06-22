import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/database_provider.dart';
import 'package:guaca/features/debts/data/credit_repository.dart';
import 'package:guaca/features/debts/data/financial_parameters_repository.dart';
import 'package:guaca/features/debts/data/informal_debt_repository.dart';
import 'package:guaca/features/debts/data/informal_debt_view.dart';

final creditRepositoryProvider = Provider<CreditRepository>((ref) {
  return CreditRepository(ref.watch(databaseProvider));
});

final informalDebtRepositoryProvider =
    Provider<InformalDebtRepository>((ref) {
  return InformalDebtRepository(ref.watch(databaseProvider));
});

final financialParametersRepositoryProvider =
    Provider<FinancialParametersRepository>((ref) {
  return FinancialParametersRepository(ref.watch(databaseProvider));
});

/// Créditos formales activos. Reactivo.
final creditsProvider = StreamProvider<List<Credit>>((ref) {
  return ref.watch(creditRepositoryProvider).watchActiveCredits();
});

/// Usura de consumo vigente hoy (fracción E.A.). Para las alertas de tasa.
final usuraConsumoProvider = StreamProvider<double?>((ref) {
  return ref
      .watch(financialParametersRepositoryProvider)
      .watchValueFor('usura.consumo');
});

final _activeInformalDebtsProvider =
    StreamProvider<List<InformalDebt>>((ref) {
  return ref.watch(informalDebtRepositoryProvider).watchActiveDebts();
});

final _informalEntriesProvider =
    StreamProvider<List<InformalDebtEntry>>((ref) {
  return ref.watch(informalDebtRepositoryProvider).watchAllEntries();
});

/// Deudas informales activas con su saldo derivado (suma de movimientos).
/// Combina los dos streams y propaga loading/error de cualquiera.
final informalDebtsProvider =
    Provider<AsyncValue<List<InformalDebtView>>>((ref) {
  final debtsAsync = ref.watch(_activeInformalDebtsProvider);
  final entriesAsync = ref.watch(_informalEntriesProvider);

  return debtsAsync.when(
    loading: () => const AsyncValue.loading(),
    error: AsyncValue.error,
    data: (debts) => entriesAsync.when(
      loading: () => const AsyncValue.loading(),
      error: AsyncValue.error,
      data: (entries) {
        final balanceByDebt = <int, int>{};
        for (final e in entries) {
          balanceByDebt.update(e.debtId, (a) => a + e.amount,
              ifAbsent: () => e.amount);
        }
        return AsyncValue.data([
          for (final d in debts)
            InformalDebtView(debt: d, balance: balanceByDebt[d.id] ?? 0),
        ]);
      },
    ),
  );
});
