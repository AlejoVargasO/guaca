import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/categories_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/reports/domain/category_breakdown.dart';
import 'package:guaca/features/transactions/data/transaction_repository.dart';

void main() {
  test('expenseBreakdown: agrupa gastos por categoría, ignora ingresos y '
      'maneja los sin categoría, ordenado de mayor a menor', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TransactionRepository(db);

    final accountId = await db.into(db.accounts).insert(
          AccountsCompanion.insert(name: 'Efectivo', type: AccountType.efectivo),
        );
    final cats = await db.select(db.categories).get(); // sembradas en beforeOpen
    final expenseCats = cats.where((c) => c.kind == CategoryKind.expense).toList();
    final incomeCat = cats.firstWhere((c) => c.kind == CategoryKind.income);
    final catA = expenseCats[0];
    final catB = expenseCats[1];

    Future<void> add(int amount, TransactionType type, int? categoryId) =>
        repo.createTransaction(
          type: type,
          amount: amount,
          accountId: accountId,
          categoryId: categoryId,
          date: DateTime(2026, 6, 10),
        );

    await add(100000, TransactionType.expense, catA.id);
    await add(50000, TransactionType.expense, catA.id); // catA total 150.000
    await add(80000, TransactionType.expense, catB.id);
    await add(200000, TransactionType.income, incomeCat.id); // ignorado
    await add(30000, TransactionType.expense, null); // sin categoría

    final views = await repo.watchMonth(2026, 6).first;
    final slices = expenseBreakdown(views);

    expect(slices.length, 3);
    // Ordenado de mayor a menor.
    expect(slices[0].amount, 150000);
    expect(slices[0].name, catA.name);
    expect(slices[1].amount, 80000);
    expect(slices[1].name, catB.name);
    expect(slices[2].amount, 30000);
    expect(slices[2].name, 'Sin categoría');
    expect(slices[2].color, kUncategorizedColor);

    // El ingreso no entra en el desglose de gastos.
    final total = slices.fold<int>(0, (a, s) => a + s.amount);
    expect(total, 260000);
  });

  group('largestRemainderPercents', () {
    test('los porcentajes siempre suman 100', () {
      for (final values in [
        [100, 100, 100], // 3 iguales (antes 33+33+33=99)
        [50, 50, 50, 50, 50, 50, 50, 50], // 8 iguales (antes 13×8=104)
        [990000, 5000, 5000], // dominante + chicos (antes 99+1+1=101)
        [1, 1, 1, 1, 1, 1, 1], // 7 iguales (antes 14×7=98)
      ]) {
        final pcts = largestRemainderPercents(values);
        expect(pcts.fold<int>(0, (a, p) => a + p), 100, reason: '$values');
      }
    });

    test('total 0 devuelve ceros', () {
      expect(largestRemainderPercents([0, 0]), [0, 0]);
    });

    test('respeta el orden de entrada', () {
      final pcts = largestRemainderPercents([300000, 100000]);
      expect(pcts.length, 2);
      expect(pcts[0], greaterThan(pcts[1]));
    });
  });
}
