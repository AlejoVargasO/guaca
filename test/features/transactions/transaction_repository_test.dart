import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/transactions/data/transaction_repository.dart';

void main() {
  late AppDatabase db;
  late TransactionRepository repo;
  late int accountId;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = TransactionRepository(db);
    accountId = await db.into(db.accounts).insert(
          AccountsCompanion.insert(
            name: 'Efectivo',
            type: AccountType.efectivo,
            balance: const Value(100000),
          ),
        );
  });

  tearDown(() => db.close());

  Future<int> balanceOf(int id) async {
    final account =
        await (db.select(db.accounts)..where((a) => a.id.equals(id)))
            .getSingle();
    return account.balance;
  }

  test('un gasto resta del saldo', () async {
    await repo.createTransaction(
      type: TransactionType.expense,
      amount: 30000,
      accountId: accountId,
      date: DateTime(2026, 6, 1),
    );
    expect(await balanceOf(accountId), 70000);
  });

  test('un ingreso suma al saldo', () async {
    await repo.createTransaction(
      type: TransactionType.income,
      amount: 50000,
      accountId: accountId,
      date: DateTime(2026, 6, 1),
    );
    expect(await balanceOf(accountId), 150000);
  });

  test('borrar un movimiento revierte su efecto sobre el saldo', () async {
    final id = await repo.createTransaction(
      type: TransactionType.expense,
      amount: 30000,
      accountId: accountId,
      date: DateTime(2026, 6, 1),
    );
    expect(await balanceOf(accountId), 70000);

    await repo.deleteTransaction(id);
    expect(await balanceOf(accountId), 100000);
  });

  test('editar el monto ajusta el saldo correctamente', () async {
    final id = await repo.createTransaction(
      type: TransactionType.expense,
      amount: 30000,
      accountId: accountId,
      date: DateTime(2026, 6, 1),
    );
    expect(await balanceOf(accountId), 70000);

    await repo.updateTransaction(
      id: id,
      type: TransactionType.expense,
      amount: 50000,
      accountId: accountId,
      date: DateTime(2026, 6, 1),
    );
    expect(await balanceOf(accountId), 50000);
  });

  test('editar y cambiar de cuenta mueve el efecto entre cuentas', () async {
    final otherId = await db.into(db.accounts).insert(
          AccountsCompanion.insert(
            name: 'Nequi',
            type: AccountType.billetera,
            balance: const Value(0),
          ),
        );

    final id = await repo.createTransaction(
      type: TransactionType.expense,
      amount: 20000,
      accountId: accountId,
      date: DateTime(2026, 6, 1),
    );
    expect(await balanceOf(accountId), 80000);

    // Mover el mismo gasto a la otra cuenta.
    await repo.updateTransaction(
      id: id,
      type: TransactionType.expense,
      amount: 20000,
      accountId: otherId,
      date: DateTime(2026, 6, 1),
    );

    // La primera cuenta vuelve a su saldo original; la otra recibe el gasto.
    expect(await balanceOf(accountId), 100000);
    expect(await balanceOf(otherId), -20000);
  });

  test('cambiar de gasto a ingreso invierte el efecto', () async {
    final id = await repo.createTransaction(
      type: TransactionType.expense,
      amount: 40000,
      accountId: accountId,
      date: DateTime(2026, 6, 1),
    );
    expect(await balanceOf(accountId), 60000);

    await repo.updateTransaction(
      id: id,
      type: TransactionType.income,
      amount: 40000,
      accountId: accountId,
      date: DateTime(2026, 6, 1),
    );
    // Revierte −40000 (vuelve a 100000) y aplica +40000 → 140000.
    expect(await balanceOf(accountId), 140000);
  });
}
