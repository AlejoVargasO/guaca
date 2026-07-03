import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/categories_table.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/core/notifications/notification_service.dart';
import 'package:guaca/features/budgets/data/budget_alert_service.dart';
import 'package:guaca/features/budgets/data/budget_repository.dart';
import 'package:guaca/features/reports/domain/bucket_breakdown.dart';
import 'package:intl/date_symbol_data_local.dart';

/// Doble del servicio de notificaciones: graba lo mostrado sin tocar el plugin.
class _FakeNotifications extends NotificationService {
  final List<({int id, String title, String body})> shown = [];

  @override
  Future<void> show({
    required int id,
    required String title,
    required String body,
  }) async {
    shown.add((id: id, title: title, body: body));
  }
}

void main() {
  // El copy del aviso nombra el mes con DateFormat('es') cuando el gasto no es
  // del mes en curso: en un test plano hay que inicializar el locale (lección
  // Etapa 4).
  setUpAll(() => initializeDateFormatting('es', null));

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

  test('statusFor cuenta el gasto con tarjeta (accountId NULL), como el semáforo',
      () async {
    final db = AppDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = BudgetRepository(db);

    final cardId = await db.into(db.credits).insert(
          CreditsCompanion.insert(
            type: CreditType.creditCard,
            name: 'Visa',
            currentBalance: 0,
            tasaEa: 0.28,
          ),
        );
    final cat = (await db.select(db.categories).get())
        .firstWhere((c) => c.kind == CategoryKind.expense);
    await repo.setBudget(
        categoryId: cat.id, year: 2026, month: 6, monthlyLimit: 100000);

    // Un gasto CON TARJETA (sin cuenta): el semáforo en pantalla lo cuenta
    // (watchMonth usa left join); la alerta lo dejaba fuera con el inner join.
    await db.into(db.transactions).insert(TransactionsCompanion.insert(
          type: TransactionType.expense,
          amount: 90000,
          creditId: Value(cardId),
          categoryId: Value(cat.id),
          date: DateTime(2026, 6, 5),
        ));

    final status = await repo.statusFor(cat.id, 2026, 6);
    expect(status!.spent, 90000);
  });

  group('alerta agregada de gustos (Ocio)', () {
    late AppDatabase db;
    late BudgetRepository budgets;
    late _FakeNotifications notifications;
    late BudgetAlertService service;
    late int accountId;
    late Category wantCat;
    late Category needCat;

    setUp(() async {
      db = AppDatabase(NativeDatabase.memory());
      budgets = BudgetRepository(db);
      notifications = _FakeNotifications();
      service = BudgetAlertService(budgets, notifications);
      accountId = await db.into(db.accounts).insert(
            AccountsCompanion.insert(
                name: 'Banco', type: AccountType.cuentaBancaria),
          );
      final cats = await db.select(db.categories).get();
      wantCat = cats.firstWhere((c) => c.bucket == CategoryBucket.want);
      needCat = cats.firstWhere((c) => c.bucket == CategoryBucket.need);
    });

    tearDown(() => db.close());

    Future<void> spend(int amount, Category cat,
        {int? creditId, DateTime? date}) async {
      await db.into(db.transactions).insert(TransactionsCompanion.insert(
            type: TransactionType.expense,
            amount: amount,
            accountId: Value(creditId == null ? accountId : null),
            creditId: Value(creditId),
            categoryId: Value(cat.id),
            date: date ?? DateTime(2026, 6, 15),
          ));
    }

    test('cruzar el 85% del tope sugerido avisa UNA vez (dedup)', () async {
      // Ingreso 1.000.000 × 30% (want, 50/30/20) = tope 300.000; 260.000 = 86%.
      await spend(260000, wantCat);
      await service.onExpenseRecorded(
          categoryId: wantCat.id,
          date: DateTime(2026, 6, 15),
          monthlyIncome: 1000000);
      expect(notifications.shown.length, 1);
      expect(notifications.shown.single.body, contains('gustos'));
      expect(notifications.shown.single.body, contains('86%'));

      // Otro gasto dentro del mismo umbral: no repite.
      await spend(10000, wantCat);
      await service.onExpenseRecorded(
          categoryId: wantCat.id,
          date: DateTime(2026, 6, 16),
          monthlyIncome: 1000000);
      expect(notifications.shown.length, 1);
    });

    test('pasar el 100% avisa de nuevo, con copy sin culpa', () async {
      await spend(260000, wantCat);
      await service.onExpenseRecorded(
          categoryId: wantCat.id,
          date: DateTime(2026, 6, 15),
          monthlyIncome: 1000000);
      await spend(80000, wantCat); // 340.000 > 300.000
      await service.onExpenseRecorded(
          categoryId: wantCat.id,
          date: DateTime(2026, 6, 20),
          monthlyIncome: 1000000);
      expect(notifications.shown.length, 2);
      expect(notifications.shown.last.body, contains('Sin culpa'));
      expect(notifications.shown.last.body, contains('tope sugerido'));
    });

    test('el preset manda: con 70/20/10 el tope de gustos es 20%', () async {
      // 1.000.000 × 20% = 200.000; 180.000 = 90% → avisa con 70/20/10, no con
      // 50/30/20 (donde sería el 60%).
      await spend(180000, wantCat);
      await service.onExpenseRecorded(
          categoryId: wantCat.id,
          date: DateTime(2026, 6, 15),
          monthlyIncome: 1000000,
          preset: BucketPreset.seventyTwentyTen);
      expect(notifications.shown.length, 1);
    });

    test('con el bloqueo de app activo, el aviso NO lleva montos (L26)',
        () async {
      // La bandeja de notificaciones es legible sin pasar el AppLockGate: con
      // bloqueo activo se redacta a nivel/porcentaje, sin pesos.
      final locked = BudgetAlertService(budgets, notifications,
          isAppLockEnabled: () async => true);
      await budgets.setBudget(
          categoryId: wantCat.id, year: 2026, month: 6, monthlyLimit: 100000);
      await spend(120000, wantCat); // sobre el tope de la categoría
      await locked.onExpenseRecorded(
          categoryId: wantCat.id,
          date: DateTime(2026, 6, 15),
          monthlyIncome: 1000000);
      expect(notifications.shown, isNotEmpty);
      for (final n in notifications.shown) {
        expect(n.body.contains(r'$'), isFalse,
            reason: 'con bloqueo, sin cifras: ${n.body}');
      }
      // Sin bloqueo (el default de estos tests), el copy completo se conserva
      // — lo cubren los demás casos del grupo.
    });

    test('una categoría need no dispara la alerta de gustos', () async {
      await spend(900000, needCat);
      await service.onExpenseRecorded(
          categoryId: needCat.id,
          date: DateTime(2026, 6, 15),
          monthlyIncome: 1000000);
      expect(notifications.shown, isEmpty);
    });

    test('sin ingreso conocido, calla (no hay tope honesto)', () async {
      await spend(500000, wantCat);
      await service.onExpenseRecorded(
          categoryId: wantCat.id, date: DateTime(2026, 6, 15));
      expect(notifications.shown, isEmpty);
    });

    test('un gasto con tarjeta cuenta en el total de gustos', () async {
      final cardId = await db.into(db.credits).insert(
            CreditsCompanion.insert(
              type: CreditType.creditCard,
              name: 'Visa',
              currentBalance: 0,
              tasaEa: 0.28,
            ),
          );
      await spend(260000, wantCat, creditId: cardId);
      await service.onExpenseRecorded(
          categoryId: wantCat.id,
          date: DateTime(2026, 6, 15),
          monthlyIncome: 1000000);
      expect(notifications.shown.length, 1);
    });

    test('mes PASADO: el tope usa el ingreso REAL de ese mes, como la pantalla',
        () async {
      // Gasto backdatado al mes pasado. El ingreso real de ese mes fue
      // 2.000.000 (tope want = 600.000), aunque el estable de hoy sea
      // 1.000.000 (tope 300.000): con 350.000 la BucketsCard de ese mes está
      // a la mitad — la alerta debe callar, no contradecirla (review).
      final now = DateTime.now();
      final past = DateTime(now.year, now.month - 1, 15);
      await db.into(db.transactions).insert(TransactionsCompanion.insert(
            type: TransactionType.income,
            amount: 2000000,
            accountId: Value(accountId),
            date: DateTime(past.year, past.month, 1),
          ));
      await spend(350000, wantCat, date: past);
      await service.onExpenseRecorded(
          categoryId: wantCat.id, date: past, monthlyIncome: 1000000);
      expect(notifications.shown, isEmpty);

      // Sin ingreso real en el mes pasado, respalda al estable (sí avisa).
      final past2 = DateTime(now.year, now.month - 2, 15);
      await spend(350000, wantCat, date: past2);
      await service.onExpenseRecorded(
          categoryId: wantCat.id, date: past2, monthlyIncome: 1000000);
      expect(notifications.shown.length, 1);
    });

    test('si el total baja del umbral (editar/borrar), volver a cruzarlo re-avisa',
        () async {
      await spend(260000, wantCat);
      await service.onExpenseRecorded(
          categoryId: wantCat.id,
          date: DateTime(2026, 6, 15),
          monthlyIncome: 1000000);
      expect(notifications.shown.length, 1);

      // "Borrón": el total del mes queda en 0 → el servicio limpia el dedup.
      await db.delete(db.transactions).go();
      await service.onExpenseRecorded(
          categoryId: wantCat.id,
          date: DateTime(2026, 6, 15),
          monthlyIncome: 1000000);
      expect(notifications.shown.length, 1); // por debajo: no avisa

      // Se vuelve a cruzar el umbral: re-avisa.
      await spend(260000, wantCat);
      await service.onExpenseRecorded(
          categoryId: wantCat.id,
          date: DateTime(2026, 6, 15),
          monthlyIncome: 1000000);
      expect(notifications.shown.length, 2);
    });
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
