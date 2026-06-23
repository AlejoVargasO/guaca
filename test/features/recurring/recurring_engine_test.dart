import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/recurring_rules_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/recurring/data/recurring_engine_service.dart';
import 'package:guaca/features/recurring/data/recurring_rule_repository.dart';
import 'package:guaca/features/transactions/data/transaction_repository.dart';

void main() {
  late AppDatabase db;
  late RecurringRuleRepository rules;
  late RecurringEngineService engine;
  final today = DateTime(2026, 6, 15);

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    rules = RecurringRuleRepository(db);
    engine = RecurringEngineService(rules, TransactionRepository(db));
  });

  tearDown(() => db.close());

  Future<int> makeAccount({bool archived = false}) async {
    final id = await db.into(db.accounts).insert(
          AccountsCompanion.insert(name: 'Efectivo', type: AccountType.efectivo),
        );
    if (archived) {
      await (db.update(db.accounts)..where((a) => a.id.equals(id)))
          .write(const AccountsCompanion(archived: Value(true)));
    }
    return id;
  }

  Future<int> balanceOf(int id) async =>
      (await (db.select(db.accounts)..where((a) => a.id.equals(id))).getSingle())
          .balance;

  test('auto-registro: crea el movimiento, ajusta saldo y avanza la regla',
      () async {
    final accId = await makeAccount();
    final ruleId = await rules.createRule(
      name: 'Arriendo',
      type: TransactionType.expense,
      amount: 1200000,
      accountId: accId,
      frequency: RecurringFrequency.mensual,
      dayOfMonth: 15,
      startDate: today,
      autoRegister: true,
    );

    final created = await engine.runDueAutoRegistrations(today: today);
    expect(created, 1);

    final txs = await db.select(db.transactions).get();
    expect(txs.length, 1);
    expect(txs.single.amount, 1200000);
    expect(txs.single.type, TransactionType.expense);
    expect(txs.single.date, today);
    expect(txs.single.note, 'Recurrente: Arriendo');

    // El gasto bajó el saldo de la cuenta (no es tarjeta).
    final acc =
        await (db.select(db.accounts)..where((a) => a.id.equals(accId))).getSingle();
    expect(acc.balance, -1200000);

    // La regla avanzó al mes siguiente y registró su última ejecución.
    final rule = await (db.select(db.recurringRules)
          ..where((r) => r.id.equals(ruleId)))
        .getSingle();
    expect(rule.nextDueDate, DateTime(2026, 7, 15));
    expect(rule.lastExecutedDate, today);
  });

  test('modo recordatorio: el motor NO lo registra solo', () async {
    final accId = await makeAccount();
    final ruleId = await rules.createRule(
      name: 'Netflix',
      type: TransactionType.expense,
      amount: 38000,
      accountId: accId,
      frequency: RecurringFrequency.mensual,
      dayOfMonth: 15,
      startDate: today,
      autoRegister: false,
    );

    final created = await engine.runDueAutoRegistrations(today: today);
    expect(created, 0);
    expect((await db.select(db.transactions).get()), isEmpty);

    // La regla no se movió: sigue vencida para que el usuario la confirme.
    final rule = await (db.select(db.recurringRules)
          ..where((r) => r.id.equals(ruleId)))
        .getSingle();
    expect(rule.nextDueDate, today);
    expect(rule.lastExecutedDate, isNull);
  });

  test('registerOnce confirma una regla de recordatorio de un toque', () async {
    final accId = await makeAccount();
    final ruleId = await rules.createRule(
      name: 'Netflix',
      type: TransactionType.expense,
      amount: 38000,
      accountId: accId,
      frequency: RecurringFrequency.mensual,
      dayOfMonth: 15,
      startDate: today,
      autoRegister: false,
    );
    final rule = await (db.select(db.recurringRules)
          ..where((r) => r.id.equals(ruleId)))
        .getSingle();

    await engine.registerOnce(rule, today: today);

    expect((await db.select(db.transactions).get()).single.amount, 38000);
    final updated = await (db.select(db.recurringRules)
          ..where((r) => r.id.equals(ruleId)))
        .getSingle();
    expect(updated.nextDueDate, DateTime(2026, 7, 15));
  });

  test('salta las reglas cuya cuenta está archivada', () async {
    final accId = await makeAccount(archived: true);
    await rules.createRule(
      name: 'Vieja',
      type: TransactionType.expense,
      amount: 50000,
      accountId: accId,
      frequency: RecurringFrequency.mensual,
      dayOfMonth: 15,
      startDate: today,
      autoRegister: true,
    );

    final created = await engine.runDueAutoRegistrations(today: today);
    expect(created, 0);
    expect((await db.select(db.transactions).get()), isEmpty);
  });

  test('auto-registro materializa TODAS las ocurrencias atrasadas (catch-up)',
      () async {
    final accId = await makeAccount();
    await rules.createRule(
      name: 'Arriendo',
      type: TransactionType.expense,
      amount: 1000000,
      accountId: accId,
      frequency: RecurringFrequency.mensual,
      dayOfMonth: 1,
      startDate: DateTime(2026, 1, 1),
      autoRegister: true,
    );

    // App no abierta hasta el 10-abr: vencen 1-ene, 1-feb, 1-mar, 1-abr = 4.
    final created =
        await engine.runDueAutoRegistrations(today: DateTime(2026, 4, 10));
    expect(created, 4);

    final txs = await db.select(db.transactions).get();
    expect(txs.length, 4);
    expect(
      txs.map((t) => t.date).toSet(),
      {
        DateTime(2026, 1, 1),
        DateTime(2026, 2, 1),
        DateTime(2026, 3, 1),
        DateTime(2026, 4, 1),
      },
    );
    expect(await balanceOf(accId), -4000000); // 4 × 1.000.000

    final rule = (await db.select(db.recurringRules).get()).single;
    expect(rule.nextDueDate, DateTime(2026, 5, 1)); // primer futuro
  });

  test('auto-registro respeta endDate (no crea fuera de rango y desactiva)',
      () async {
    final accId = await makeAccount();
    await rules.createRule(
      name: 'Plan corto',
      type: TransactionType.expense,
      amount: 50000,
      accountId: accId,
      frequency: RecurringFrequency.mensual,
      dayOfMonth: 1,
      startDate: DateTime(2026, 1, 1),
      endDate: DateTime(2026, 2, 15), // cubre 1-ene y 1-feb, NO 1-mar
      autoRegister: true,
    );

    final created =
        await engine.runDueAutoRegistrations(today: DateTime(2026, 6, 10));
    expect(created, 2); // solo 1-ene y 1-feb

    final rule = (await db.select(db.recurringRules).get()).single;
    expect(rule.isActive, isFalse); // pasó endDate → desactivada
  });
}
