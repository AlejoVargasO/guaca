import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/emergency/domain/emergency_fund.dart';
import 'package:guaca/features/reports/domain/bucket_breakdown.dart';
import 'package:guaca/features/transactions/data/transaction_repository.dart';

void main() {
  group('EmergencyFund', () {
    test('meta = necesidad mensual × meses; progreso, restante y sugerido', () {
      const f = EmergencyFund(
        monthlyNeed: 1000000,
        months: 6,
        currentSaved: 3000000,
        hasNeedData: true,
      );
      expect(f.target, 6000000);
      expect(f.remaining, 3000000);
      expect(f.progress, closeTo(0.5, 1e-9));
      expect(f.achieved, isFalse);
      expect(f.suggestedMonthly, 250000); // (3.000.000 / 12) hacia arriba
    });

    test('logrado: progreso topado a 1, restante y sugerido 0', () {
      const f = EmergencyFund(
        monthlyNeed: 500000,
        months: 3,
        currentSaved: 2000000,
        hasNeedData: true,
      );
      expect(f.target, 1500000);
      expect(f.achieved, isTrue);
      expect(f.remaining, 0);
      expect(f.progress, 1.0);
      expect(f.suggestedMonthly, 0);
    });

    test('sin datos: meta 0, progreso 0, no logrado', () {
      const f = EmergencyFund(
        monthlyNeed: 0,
        months: 6,
        currentSaved: 100000,
        hasNeedData: false,
      );
      expect(f.target, 0);
      expect(f.progress, 0);
      expect(f.remaining, 0);
      expect(f.achieved, isFalse);
    });
  });

  group('averageMonthlyNeed', () {
    test('promedia solo los meses PASADOS con gasto esencial > 0', () {
      expect(averageMonthlyNeed([0, 600000, 800000]), 700000);
      expect(averageMonthlyNeed([1000000]), 1000000);
      expect(averageMonthlyNeed([0, 0, 0]), isNull);
      expect(averageMonthlyNeed(const <int>[]), isNull);
    });

    test('el mes en curso incompleto NO diluye la meta (L20)', () {
      // Dos meses estables de $2M y un mercado de $50.000 el día 1: la meta
      // NO cae a ~2/3 — el mes en curso queda fuera del promedio.
      expect(
        averageMonthlyNeed([2000000, 2000000], currentMonth: 50000),
        2000000,
      );
    });

    test('usuario nuevo: solo el mes en curso sirve de estimación provisional',
        () {
      expect(averageMonthlyNeed([0, 0], currentMonth: 350000), 350000);
      // Sin dato alguno, sigue sin meta.
      expect(averageMonthlyNeed([0, 0], currentMonth: 0), isNull);
    });
  });

  test('needExpenseTotal suma solo gastos del cubo "necesidad"', () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final tx = TransactionRepository(db);
    final acc = await db.into(db.accounts).insert(
          AccountsCompanion.insert(name: 'Efectivo', type: AccountType.efectivo),
        );
    final cats = await db.select(db.categories).get();
    final need = cats.firstWhere((c) => c.name == 'Mercado'); // necesidad
    final want = cats.firstWhere((c) => c.name == 'Restaurantes'); // gusto

    await tx.createTransaction(
        type: TransactionType.expense,
        amount: 400000,
        accountId: acc,
        categoryId: need.id,
        date: DateTime(2026, 6, 2));
    await tx.createTransaction(
        type: TransactionType.expense,
        amount: 100000,
        accountId: acc,
        categoryId: want.id,
        date: DateTime(2026, 6, 3));
    await tx.createTransaction(
        type: TransactionType.income,
        amount: 999,
        accountId: acc,
        categoryId: null,
        date: DateTime(2026, 6, 1));

    final views = await tx.watchMonth(2026, 6).first;
    expect(needExpenseTotal(views), 400000);
  });
}
