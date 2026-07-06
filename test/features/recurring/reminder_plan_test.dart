import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/core/database/tables/recurring_rules_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/debts/data/credit_repository.dart';
import 'package:guaca/features/recurring/data/recurring_rule_repository.dart';
import 'package:guaca/features/recurring/domain/reminder_plan.dart';

/// Prueba la decisión pura de QUÉ recordatorios agendar (sin plugin ni reloj).
/// Construye las filas reales (Credit/RecurringRule) vía BD en memoria y las pasa
/// a [planReminders].
void main() {
  late AppDatabase db;
  late CreditRepository credits;
  late RecurringRuleRepository rules;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    credits = CreditRepository(db);
    rules = RecurringRuleRepository(db);
  });
  tearDown(() => db.close());

  Future<List<Credit>> activeCredits() => credits.watchActiveCredits().first;
  Future<List<RecurringRule>> activeRules() => rules.watchActiveRules().first;

  Future<int> makeAccount() => db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(name: 'Efectivo', type: AccountType.efectivo),
      );

  Future<void> makeCard({
    int? cutDay,
    int? paymentDueDay,
    int balance = 1000000,
  }) async {
    await credits.createCard(
      name: 'Visa',
      currentBalance: balance,
      tasaEa: 0.28,
      cutDay: cutDay,
      paymentDueDay: paymentDueDay,
      minPaymentType: MinPaymentType.percentOfBalance,
      minPaymentValue: 0.04,
    );
  }

  test('tarjeta con corte y límite → dos avisos (límite y corte)', () async {
    await makeCard(cutDay: 15, paymentDueDay: 5);
    final now = DateTime(2026, 6, 1, 8);

    final planned = planReminders(
      credits: await activeCredits(),
      rules: await activeRules(),
      now: now,
    );

    final due = planned.firstWhere((p) => p.key.startsWith('credit:'));
    final cut = planned.firstWhere((p) => p.key.startsWith('credit-cut:'));
    expect(planned.length, 2);

    // Desde el 1 de junio, ambos días son futuros: corte el 15, límite el 5.
    expect(cut.at, DateTime(2026, 6, 15, 9));
    expect(due.at, DateTime(2026, 6, 5, 9));
    // El aviso de corte menciona la PRÓXIMA fecha límite (desambigua el mes).
    expect(cut.body, contains('próxima fecha límite (día 5)'));
    expect(cut.title, contains('Corte'));
  });

  test('tarjeta en \$0 no recibe aviso de corte (sí el de límite)', () async {
    await makeCard(cutDay: 15, paymentDueDay: 5, balance: 0);
    final planned = planReminders(
      credits: await activeCredits(),
      rules: await activeRules(),
      now: DateTime(2026, 6, 1, 8),
    );
    // Solo el de límite: en $0, "paga el total" del corte sería falsa alarma.
    expect(planned.length, 1);
    expect(planned.single.key, startsWith('credit:'));
  });

  test('corte == límite → solo un aviso (no dos al mismo instante)', () async {
    await makeCard(cutDay: 5, paymentDueDay: 5);
    final planned = planReminders(
      credits: await activeCredits(),
      rules: await activeRules(),
      now: DateTime(2026, 6, 1, 8),
    );
    expect(planned.length, 1);
    expect(planned.single.key, startsWith('credit:'));
  });

  test(
    'now entre límite y corte: el límite salta de mes, el corte es este mes',
    () async {
      await makeCard(cutDay: 20, paymentDueDay: 5);
      // El 10 de junio: el 5 ya pasó (límite → 5 de julio); el corte (20) es futuro.
      final planned = planReminders(
        credits: await activeCredits(),
        rules: await activeRules(),
        now: DateTime(2026, 6, 10, 8),
      );
      final due = planned.firstWhere((p) => p.key.startsWith('credit:'));
      final cut = planned.firstWhere((p) => p.key.startsWith('credit-cut:'));
      expect(due.at, DateTime(2026, 7, 5, 9));
      expect(cut.at, DateTime(2026, 6, 20, 9));
      // El corte aún así habla de la "próxima fecha límite (día 5)" sin ambigüedad.
      expect(cut.body, contains('próxima fecha límite (día 5)'));
    },
  );

  test('tarjeta solo con límite → un aviso de límite', () async {
    await makeCard(paymentDueDay: 20);
    final planned = planReminders(
      credits: await activeCredits(),
      rules: await activeRules(),
      now: DateTime(2026, 6, 1, 8),
    );
    expect(planned.length, 1);
    expect(planned.single.key, startsWith('credit:'));
    expect(planned.single.at, DateTime(2026, 6, 20, 9));
  });

  test(
    'tarjeta solo con corte → un aviso de corte con copy genérico',
    () async {
      await makeCard(cutDay: 10);
      final planned = planReminders(
        credits: await activeCredits(),
        rules: await activeRules(),
        now: DateTime(2026, 6, 1, 8),
      );
      expect(planned.length, 1);
      expect(planned.single.key, startsWith('credit-cut:'));
      expect(planned.single.body, contains('antes de la fecha límite'));
    },
  );

  test('tarjeta sin fechas → sin avisos', () async {
    await makeCard();
    final planned = planReminders(
      credits: await activeCredits(),
      rules: await activeRules(),
      now: DateTime(2026, 6, 1, 8),
    );
    expect(planned, isEmpty);
  });

  test('un préstamo con día de pago NO genera aviso (solo tarjetas)', () async {
    await credits.createLoan(
      name: 'Crédito carro',
      principal: 5000000,
      tasaEa: 0.2,
      termMonths: 36,
      paymentDueDay: 5,
    );
    final planned = planReminders(
      credits: await activeCredits(),
      rules: await activeRules(),
      now: DateTime(2026, 6, 1, 8),
    );
    expect(planned, isEmpty);
  });

  test('el corte salta al próximo mes si el día de este ya pasó', () async {
    await makeCard(cutDay: 15);
    // 15 a las 10:00: el aviso de las 9:00 de hoy ya pasó → próximo mes.
    final planned = planReminders(
      credits: await activeCredits(),
      rules: await activeRules(),
      now: DateTime(2026, 6, 15, 10),
    );
    expect(planned.single.at, DateTime(2026, 7, 15, 9));
  });

  test(
    'regla en modo recordatorio futura sí avisa; auto-registro no',
    () async {
      final accId = await makeAccount();
      // Recordatorio (autoRegister=false), vencimiento futuro.
      await rules.createRule(
        name: 'Arriendo',
        type: TransactionType.expense,
        amount: 1200000,
        accountId: accId,
        frequency: RecurringFrequency.mensual,
        dayOfMonth: 30,
        startDate: DateTime(2026, 6, 30),
      );
      // Auto-registro: no avisa (se registra solo).
      await rules.createRule(
        name: 'Netflix',
        type: TransactionType.expense,
        amount: 38000,
        accountId: accId,
        frequency: RecurringFrequency.mensual,
        dayOfMonth: 30,
        startDate: DateTime(2026, 6, 30),
        autoRegister: true,
      );

      final planned = planReminders(
        credits: await activeCredits(),
        rules: await activeRules(),
        now: DateTime(2026, 6, 1, 8),
      );
      expect(planned.length, 1);
      expect(planned.single.key, 'rule:1');
      expect(planned.single.at, DateTime(2026, 6, 30, 9));
    },
  );

  test('regla de INGRESO en modo recordatorio usa copy de ingreso', () async {
    final accId = await makeAccount();
    await rules.createRule(
      name: 'Nómina',
      type: TransactionType.income,
      amount: 3000000,
      accountId: accId,
      frequency: RecurringFrequency.mensual,
      dayOfMonth: 30,
      startDate: DateTime(2026, 6, 30),
    );
    final planned = planReminders(
      credits: await activeCredits(),
      rules: await activeRules(),
      now: DateTime(2026, 6, 1, 8),
    );
    // Un ingreso no se "paga": '¿Ya pagaste Nómina?' preguntaba si el usuario
    // pagó su propio sueldo (auditoría final L30).
    expect(planned.single.title, '¿Ya recibiste Nómina?');
    expect(planned.single.body, contains('ingreso'));
  });

  test('regla con vencimiento pasada su fecha de fin NO se agenda', () async {
    final accId = await makeAccount();
    final id = await rules.createRule(
      name: 'Plan viejo',
      type: TransactionType.expense,
      amount: 50000,
      accountId: accId,
      frequency: RecurringFrequency.mensual,
      dayOfMonth: 30,
      startDate: DateTime(2026, 6, 30),
      endDate: DateTime(2026, 7, 31),
    );
    // Simula una regla cuyo vencimiento quedó fuera de rango (dato viejo):
    // jamás va a registrarse → tampoco debe recordarse.
    await (db.update(db.recurringRules)..where((r) => r.id.equals(id))).write(
      RecurringRulesCompanion(nextDueDate: Value(DateTime(2026, 8, 30))),
    );
    final planned = planReminders(
      credits: await activeCredits(),
      rules: await activeRules(),
      now: DateTime(2026, 6, 1, 8),
    );
    expect(planned, isEmpty);
  });

  test('regla recordatorio ya vencida (9:00 pasada) no se agenda', () async {
    final accId = await makeAccount();
    await rules.createRule(
      name: 'Arriendo',
      type: TransactionType.expense,
      amount: 1200000,
      accountId: accId,
      frequency: RecurringFrequency.mensual,
      dayOfMonth: 1,
      startDate: DateTime(2026, 6, 1),
    );
    final planned = planReminders(
      credits: await activeCredits(),
      rules: await activeRules(),
      now: DateTime(2026, 6, 1, 10), // las 9:00 del 1 ya pasaron
    );
    expect(planned, isEmpty);
  });
}
