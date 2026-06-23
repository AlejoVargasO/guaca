import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/categories_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/budgets/data/budget_alert_service.dart';
import 'package:guaca/features/budgets/data/budget_repository.dart';

void main() {
  group('budgetAlertLevel', () {
    test('coincide con el semáforo: 100% exacto = danger, sobregiro = over (N14)',
        () {
      expect(budgetAlertLevel(50000, 100000), isNull); // 50%
      expect(budgetAlertLevel(84000, 100000), isNull); // 84%
      expect(budgetAlertLevel(85000, 100000), 'danger'); // 85%
      expect(budgetAlertLevel(99000, 100000), 'danger'); // 99%
      // En el tope EXACTO no hay sobregiro (spent > limit es estricto), igual que
      // el semáforo: danger, no over. Antes la alerta decía "over" en este borde.
      expect(budgetAlertLevel(100000, 100000), 'danger'); // 100% exacto
      expect(budgetAlertLevel(100001, 100000), 'over'); // por encima del tope
      expect(budgetAlertLevel(120000, 100000), 'over'); // 120%
      expect(budgetAlertLevel(50000, 0), isNull); // sin tope
    });
  });

  test('statusFor devuelve límite, gastado y nombre de la categoría', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = BudgetRepository(db);

    final accountId = await db.into(db.accounts).insert(
          AccountsCompanion.insert(name: 'Efectivo', type: AccountType.efectivo),
        );
    final cat = (await db.select(db.categories).get())
        .firstWhere((c) => c.kind == CategoryKind.expense);
    await repo.setBudget(
        categoryId: cat.id, year: 2026, month: 6, monthlyLimit: 100000);

    Future<void> spend(int amount, DateTime date) =>
        db.into(db.transactions).insert(TransactionsCompanion.insert(
              type: TransactionType.expense,
              amount: amount,
              accountId: Value(accountId),
              categoryId: Value(cat.id),
              date: date,
            ));
    await spend(60000, DateTime(2026, 6, 5));
    await spend(30000, DateTime(2026, 6, 10)); // 90.000 = 90%
    await spend(5000, DateTime(2026, 7, 1)); // otro mes: no cuenta

    final status = await repo.statusFor(cat.id, 2026, 6);
    expect(status, isNotNull);
    expect(status!.limit, 100000);
    expect(status.spent, 90000);
    expect(status.name, cat.name);
    expect(budgetAlertLevel(status.spent, status.limit), 'danger');
  });

  test('statusFor excluye el gasto de cuentas archivadas (N9)', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = BudgetRepository(db);

    final activeId = await db.into(db.accounts).insert(
          AccountsCompanion.insert(name: 'Activa', type: AccountType.efectivo),
        );
    final archivedId = await db.into(db.accounts).insert(
          AccountsCompanion.insert(
            name: 'Archivada',
            type: AccountType.billetera,
            archived: const Value(true),
          ),
        );
    final cat = (await db.select(db.categories).get())
        .firstWhere((c) => c.kind == CategoryKind.expense);
    await repo.setBudget(
        categoryId: cat.id, year: 2026, month: 6, monthlyLimit: 100000);

    Future<void> spend(int amount, int accountId) =>
        db.into(db.transactions).insert(TransactionsCompanion.insert(
              type: TransactionType.expense,
              amount: amount,
              accountId: Value(accountId),
              categoryId: Value(cat.id),
              date: DateTime(2026, 6, 5),
            ));
    await spend(40000, activeId);
    await spend(50000, archivedId); // archivada: NO debe contar

    // statusFor debe contar solo lo de la cuenta activa, como el semáforo.
    final status = await repo.statusFor(cat.id, 2026, 6);
    expect(status!.spent, 40000);
  });
}
