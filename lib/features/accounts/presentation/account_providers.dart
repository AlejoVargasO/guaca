import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/database_provider.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/accounts/data/account_repository.dart';

/// Provee el repositorio de cuentas, conectado a la base de datos.
final accountRepositoryProvider = Provider<AccountRepository>((ref) {
  return AccountRepository(ref.watch(databaseProvider));
});

/// Lista reactiva de cuentas activas. La UI la observa con `watch` y se
/// actualiza sola cuando se agrega, edita o borra una cuenta.
final accountsProvider = StreamProvider<List<Account>>((ref) {
  return ref.watch(accountRepositoryProvider).watchActiveAccounts();
});

/// Saldo total sumando todas las cuentas. Se recalcula solo cuando la lista
/// de cuentas cambia.
final totalBalanceProvider = Provider<Money>((ref) {
  final accounts = ref.watch(accountsProvider).value ?? const <Account>[];
  final total = accounts.fold<int>(0, (sum, account) => sum + account.balance);
  return Money(total);
});
