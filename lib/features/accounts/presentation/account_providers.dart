import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/database_provider.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/accounts/data/account_repository.dart';
import 'package:guaca/features/accounts/presentation/account_format.dart';
import 'package:guaca/features/debts/domain/installment_plan.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';

/// Provee el repositorio de cuentas, conectado a la base de datos.
final accountRepositoryProvider = Provider<AccountRepository>((ref) {
  return AccountRepository(ref.watch(databaseProvider));
});

/// Lista reactiva de cuentas activas. La UI la observa con `watch` y se
/// actualiza sola cuando se agrega, edita o borra una cuenta.
final accountsProvider = StreamProvider<List<Account>>((ref) {
  return ref.watch(accountRepositoryProvider).watchActiveAccounts();
});

/// Cuentas archivadas (para la vista "Archivadas").
final archivedAccountsProvider = StreamProvider<List<Account>>((ref) {
  return ref.watch(accountRepositoryProvider).watchArchivedAccounts();
});

/// Todas las cuentas (activas + archivadas). La usa el formulario de movimientos
/// para resolver la cuenta de un movimiento aunque esté archivada.
final allAccountsProvider = StreamProvider<List<Account>>((ref) {
  return ref.watch(accountRepositoryProvider).watchAllAccounts();
});

/// Saldo total ("Tu dinero"): un solo número honesto = activos − deudas. Suma el
/// saldo de las cuentas y **resta** la deuda de las tarjetas y préstamos activos
/// (`Credit.currentBalance` rotativo) **más el pendiente de las compras a cuotas**
/// (N36/N37 Etapa 3: una compra a cuotas es deuda real, aunque viva aparte del
/// rotativo). Tras la unificación N36/N37 la deuda de tarjeta vive como `Credit`,
/// no como cuenta-tarjeta, así que se cuenta aquí (no en `signedBalance`). Se
/// recalcula cuando cambian las cuentas, los créditos o los planes a cuotas.
final totalBalanceProvider = Provider<Money>((ref) {
  return totalBalanceOf(
    ref.watch(accountsProvider).value ?? const <Account>[],
    ref.watch(creditsProvider).value ?? const <Credit>[],
    ref.watch(installmentPurchasesProvider).value ??
        const <InstallmentPurchase>[],
  );
});

/// ¿Ya cargaron las TRES fuentes de "Tu dinero"? Mientras alguna falte, el
/// total sería un **parcial inflado** (p. ej. cuentas sin las deudas) — la UI
/// debe mostrar carga, no un número falso (diferido de N36/N37 E4).
/// "Resuelta" incluye error: un stream caído usa su fallback (lista vacía) —
/// quedarse en "cargando" para siempre sería peor que el número degradado.
/// OJO: el grabador de patrimonio (`recordableNetWorthProvider`) es a propósito
/// MÁS estricto (`hasValue`): un número degradado por un stream en error se
/// puede MOSTRAR, pero nunca se PERSISTE en la curva mensual (review F3).
final totalBalanceReadyProvider = Provider<bool>((ref) =>
    !ref.watch(accountsProvider).isLoading &&
    !ref.watch(creditsProvider).isLoading &&
    !ref.watch(installmentPurchasesProvider).isLoading);

/// Cálculo **puro** de "Tu dinero" (activos − deudas): suma el saldo con signo de
/// las cuentas y **resta** el saldo rotativo de los créditos y el **pendiente** de
/// las compras a cuotas. Aislado del provider para poder probarlo sin streams.
Money totalBalanceOf(
  Iterable<Account> accounts,
  Iterable<Credit> credits,
  Iterable<InstallmentPurchase> plans,
) {
  final assets =
      accounts.fold<int>(0, (sum, account) => sum + signedBalance(account));
  final debts = credits.fold<int>(0, (sum, c) => sum + c.currentBalance);
  final installmentDebt =
      plans.fold<int>(0, (sum, p) => sum + remainingBalance(p).pesos);
  return Money(assets - debts - installmentDebt);
}
