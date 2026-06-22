import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/database_provider.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/accounts/data/account_repository.dart';
import 'package:guaca/features/accounts/presentation/account_format.dart';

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

/// Saldo total ("Tu dinero"): suma los activos y **resta** los pasivos
/// (tarjetas de crédito). Se recalcula solo cuando la lista de cuentas cambia.
final totalBalanceProvider = Provider<Money>((ref) {
  final accounts = ref.watch(accountsProvider).value ?? const <Account>[];
  final total =
      accounts.fold<int>(0, (sum, account) => sum + signedBalance(account));
  return Money(total);
});
