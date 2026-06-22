import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/accounts/data/account_repository.dart';
import 'package:guaca/features/accounts/presentation/account_format.dart';

void main() {
  late AppDatabase db;
  late AccountRepository repo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = AccountRepository(db);
  });

  tearDown(() => db.close());

  Future<int> create(String name, {bool archived = false}) {
    return db.into(db.accounts).insert(
          AccountsCompanion.insert(
            name: name,
            type: AccountType.billetera,
            balance: const Value(1000),
            archived: Value(archived),
          ),
        );
  }

  test('archivar saca la cuenta de las activas y la pone en archivadas',
      () async {
    final id = await create('Nequi');
    expect((await repo.watchActiveAccounts().first).length, 1);
    expect((await repo.watchArchivedAccounts().first).length, 0);

    await repo.archiveAccount(id);
    expect((await repo.watchActiveAccounts().first).length, 0);
    expect((await repo.watchArchivedAccounts().first).length, 1);
  });

  test('desarchivar restaura la cuenta a las activas', () async {
    final id = await create('Nequi', archived: true);
    expect((await repo.watchActiveAccounts().first).length, 0);

    await repo.unarchiveAccount(id);
    final active = await repo.watchActiveAccounts().first;
    expect(active.length, 1);
    expect(active.first.archived, isFalse);
  });

  test('eliminar una cuenta borra también sus movimientos (sin huérfanos)',
      () async {
    final id = await create('Nequi');
    await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            type: TransactionType.expense,
            amount: 5000,
            accountId: id,
            date: DateTime(2026, 6, 1),
          ),
        );
    expect(await repo.transactionCount(id), 1);

    await repo.deleteAccount(id);

    final remaining = await db.select(db.transactions).get();
    expect(remaining, isEmpty);
    expect((await repo.watchAllAccounts().first).length, 0);
  });

  group('signedBalance', () {
    Account account(AccountType type, int balance) => Account(
          id: 1,
          name: 'x',
          type: type,
          balance: balance,
          archived: false,
          createdAt: DateTime(2026),
          updatedAt: DateTime(2026),
        );

    test('una tarjeta de crédito cuenta como pasivo (negativo)', () {
      expect(signedBalance(account(AccountType.tarjetaCredito, 3000000)),
          -3000000);
    });

    test('una cuenta normal suma tal cual', () {
      expect(signedBalance(account(AccountType.efectivo, 500000)), 500000);
    });
  });
}
