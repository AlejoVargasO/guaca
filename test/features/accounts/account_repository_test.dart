import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/recurring_rules_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/accounts/data/account_repository.dart';
import 'package:guaca/features/accounts/presentation/account_format.dart';
import 'package:guaca/features/transactions/data/transaction_repository.dart';

void main() {
  late AppDatabase db;
  late AccountRepository repo;
  late TransactionRepository txRepo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = AccountRepository(db);
    txRepo = TransactionRepository(db);
  });

  tearDown(() => db.close());

  Future<int> create(String name, {bool archived = false}) {
    return db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: name,
            type: AccountType.billetera,
            balance: const Value(1000),
            archived: Value(archived),
          ),
        );
  }

  test(
    'archivar saca la cuenta de las activas y la pone en archivadas',
    () async {
      final id = await create('Nequi');
      expect((await repo.watchActiveAccounts().first).length, 1);
      expect((await repo.watchArchivedAccounts().first).length, 0);

      await repo.archiveAccount(id);
      expect((await repo.watchActiveAccounts().first).length, 0);
      expect((await repo.watchArchivedAccounts().first).length, 1);
    },
  );

  test('desarchivar restaura la cuenta a las activas', () async {
    final id = await create('Nequi', archived: true);
    expect((await repo.watchActiveAccounts().first).length, 0);

    await repo.unarchiveAccount(id);
    final active = await repo.watchActiveAccounts().first;
    expect(active.length, 1);
    expect(active.first.archived, isFalse);
  });

  test(
    'eliminar una cuenta borra también sus movimientos (sin huérfanos)',
    () async {
      final id = await create('Nequi');
      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              type: TransactionType.expense,
              amount: 5000,
              accountId: Value(id),
              date: DateTime(2026, 6, 1),
            ),
          );
      expect(await repo.transactionCount(id), 1);

      await repo.deleteAccount(id);

      final remaining = await db.select(db.transactions).get();
      expect(remaining, isEmpty);
      expect((await repo.watchAllAccounts().first).length, 0);
    },
  );

  test(
    'eliminar una cuenta con una regla recurrente no falla por la FK',
    () async {
      final id = await create('Banco');
      await db
          .into(db.recurringRules)
          .insert(
            RecurringRulesCompanion.insert(
              name: 'Arriendo',
              type: TransactionType.expense,
              amount: 1000000,
              accountId: Value(id),
              frequency: RecurringFrequency.mensual,
              startDate: DateTime(2026, 6, 1),
              nextDueDate: DateTime(2026, 6, 1),
            ),
          );

      // Con las foreign keys activas (beforeOpen), borrar la cuenta fallaba con
      // FOREIGN KEY (787) si no se borraban antes sus reglas. No debe lanzar.
      await repo.deleteAccount(id);

      expect(await db.select(db.recurringRules).get(), isEmpty);
      expect(await repo.watchAllAccounts().first, isEmpty);
    },
  );

  Future<int> balanceOf(int id) async => (await (db.select(
    db.accounts,
  )..where((a) => a.id.equals(id))).getSingle()).balance;

  test(
    'transactionCount incluye las transferencias donde la cuenta es DESTINO',
    () async {
      final origen = await create('Banco');
      final destino = await create('Efectivo');
      await txRepo.createTransfer(
        amount: 1000,
        fromAccountId: origen,
        toAccountId: destino,
        date: DateTime(2026, 6, 1),
      );
      // El destino "no tiene movimientos propios" pero recibió una transferencia:
      // el conteo debe reflejarla (antes daba 0 y el aviso de borrado mentía).
      expect(await repo.transactionCount(destino), 1);
      expect(await repo.transactionCount(origen), 1);
    },
  );

  test('borrar la cuenta ORIGEN de una transferencia conserva el saldo del '
      'destino y no deja filas', () async {
    final origen = await create('Banco'); // saldo 1000
    final destino = await create('Efectivo'); // saldo 1000
    await txRepo.createTransfer(
      amount: 1000,
      fromAccountId: origen,
      toAccountId: destino,
      date: DateTime(2026, 6, 1),
    );
    expect(await balanceOf(origen), 0);
    expect(await balanceOf(destino), 2000);

    await repo.deleteAccount(origen);

    // El destino conserva su saldo real (el dinero de verdad se movió ahí); la
    // transferencia se borró sin dejar huérfanas.
    expect(await balanceOf(destino), 2000);
    expect(await db.select(db.transactions).get(), isEmpty);
    final accounts = await repo.watchAllAccounts().first;
    expect(accounts.map((a) => a.id), [destino]);
  });

  test('borrar la cuenta DESTINO de una transferencia conserva el saldo del '
      'origen y no deja transferencias huérfanas', () async {
    final origen = await create('Banco'); // saldo 1000
    final destino = await create('Efectivo'); // saldo 1000
    await txRepo.createTransfer(
      amount: 1000,
      fromAccountId: origen,
      toAccountId: destino,
      date: DateTime(2026, 6, 1),
    );
    expect(await balanceOf(origen), 0);

    await repo.deleteAccount(destino);

    // El origen conserva su saldo (de verdad envió el dinero); la transferencia
    // entrante se borró en vez de quedar huérfana con toAccountId NULL.
    expect(await balanceOf(origen), 0);
    expect(await db.select(db.transactions).get(), isEmpty);
    final accounts = await repo.watchAllAccounts().first;
    expect(accounts.map((a) => a.id), [origen]);
  });

  group('signedBalance', () {
    Account account(AccountType type, int balance) => Account(
      id: 1,
      name: 'x',
      type: type,
      balance: balance,
      archived: false,
      gmfExempt: false,
      createdAt: DateTime(2026),
      updatedAt: DateTime(2026),
    );

    test('una tarjeta de crédito cuenta como pasivo (negativo)', () {
      expect(
        signedBalance(account(AccountType.tarjetaCredito, 3000000)),
        -3000000,
      );
    });

    test('una cuenta normal suma tal cual', () {
      expect(signedBalance(account(AccountType.efectivo, 500000)), 500000);
    });
  });
}
