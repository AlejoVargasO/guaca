import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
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
    engine = RecurringEngineService(rules, TransactionRepository(db), db);
  });

  tearDown(() => db.close());

  Future<int> makeAccount({bool archived = false}) async {
    final id = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: 'Efectivo',
            type: AccountType.efectivo,
          ),
        );
    if (archived) {
      await (db.update(db.accounts)..where((a) => a.id.equals(id))).write(
        const AccountsCompanion(archived: Value(true)),
      );
    }
    return id;
  }

  Future<int> balanceOf(int id) async => (await (db.select(
    db.accounts,
  )..where((a) => a.id.equals(id))).getSingle()).balance;

  test(
    'auto-registro: crea el movimiento, ajusta saldo y avanza la regla',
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
      final acc = await (db.select(
        db.accounts,
      )..where((a) => a.id.equals(accId))).getSingle();
      expect(acc.balance, -1200000);

      // La regla avanzó al mes siguiente y registró su última ejecución.
      final rule = await (db.select(
        db.recurringRules,
      )..where((r) => r.id.equals(ruleId))).getSingle();
      expect(rule.nextDueDate, DateTime(2026, 7, 15));
      expect(rule.lastExecutedDate, today);
    },
  );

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
    final rule = await (db.select(
      db.recurringRules,
    )..where((r) => r.id.equals(ruleId))).getSingle();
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
    final rule = await (db.select(
      db.recurringRules,
    )..where((r) => r.id.equals(ruleId))).getSingle();

    await engine.registerOnce(rule, today: today);

    expect((await db.select(db.transactions).get()).single.amount, 38000);
    final updated = await (db.select(
      db.recurringRules,
    )..where((r) => r.id.equals(ruleId))).getSingle();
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

  test(
    'auto-registro materializa TODAS las ocurrencias atrasadas (catch-up)',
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
      final created = await engine.runDueAutoRegistrations(
        today: DateTime(2026, 4, 10),
      );
      expect(created, 4);

      final txs = await db.select(db.transactions).get();
      expect(txs.length, 4);
      expect(txs.map((t) => t.date).toSet(), {
        DateTime(2026, 1, 1),
        DateTime(2026, 2, 1),
        DateTime(2026, 3, 1),
        DateTime(2026, 4, 1),
      });
      expect(await balanceOf(accId), -4000000); // 4 × 1.000.000

      final rule = (await db.select(db.recurringRules).get()).single;
      expect(rule.nextDueDate, DateTime(2026, 5, 1)); // primer futuro
    },
  );

  test(
    'dos pasadas solapadas del motor crean UNA sola tanda (carrera boot/resume)',
    () async {
      final accId = await makeAccount();
      await rules.createRule(
        name: 'Arriendo',
        type: TransactionType.expense,
        amount: 1200000,
        accountId: accId,
        frequency: RecurringFrequency.mensual,
        dayOfMonth: 15,
        startDate: today,
        autoRegister: true,
      );

      // Sin await entre medias: simula boot y resume disparando casi a la vez.
      final results = await Future.wait([
        engine.runDueAutoRegistrations(today: today),
        engine.runDueAutoRegistrations(today: today),
      ]);

      // Ambas llamadas comparten la MISMA pasada (_inFlight): un solo movimiento.
      expect(results, [1, 1]);
      expect((await db.select(db.transactions).get()).length, 1);
      expect(await balanceOf(accId), -1200000);
    },
  );

  test(
    'registerOnce doble con la misma regla stale NO duplica (doble tap)',
    () async {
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
      final rule = await (db.select(
        db.recurringRules,
      )..where((r) => r.id.equals(ruleId))).getSingle();

      // El doble tap invoca dos veces con el MISMO objeto (la UI aún no
      // reconstruyó): la segunda debe detectar la regla ya avanzada y no crear.
      final first = await engine.registerOnce(rule, today: today);
      final second = await engine.registerOnce(rule, today: today);

      expect(first, RegisterOnceResult.created);
      expect(second, RegisterOnceResult.alreadyExecuted);
      expect((await db.select(db.transactions).get()).length, 1);
      expect(await balanceOf(accId), -38000);
    },
  );

  test(
    'registerOnce sobre cuenta archivada rechaza sin avanzar la regla',
    () async {
      final accId = await makeAccount(archived: true);
      final ruleId = await rules.createRule(
        name: 'Vieja',
        type: TransactionType.expense,
        amount: 50000,
        accountId: accId,
        frequency: RecurringFrequency.mensual,
        dayOfMonth: 15,
        startDate: today,
        autoRegister: false,
      );
      final rule = await (db.select(
        db.recurringRules,
      )..where((r) => r.id.equals(ruleId))).getSingle();

      final result = await engine.registerOnce(rule, today: today);

      expect(result, RegisterOnceResult.accountArchived);
      expect((await db.select(db.transactions).get()), isEmpty);
      // La ocurrencia NO se quemó: la regla sigue en su vencimiento original.
      final after = await (db.select(
        db.recurringRules,
      )..where((r) => r.id.equals(ruleId))).getSingle();
      expect(after.nextDueDate, today);
      expect(after.lastExecutedDate, isNull);
    },
  );

  test(
    'editar una regla ya ejecutada sin pasar calendario NO re-fecha al pasado',
    () async {
      final accId = await makeAccount();
      final ruleId = await rules.createRule(
        name: 'Arriendo',
        type: TransactionType.expense,
        amount: 1000000,
        accountId: accId,
        frequency: RecurringFrequency.mensual,
        dayOfMonth: 1,
        startDate: DateTime(2026, 1, 1),
        autoRegister: true,
      );
      // El motor materializa ene-jun y avanza la regla al 1-jul.
      await engine.runDueAutoRegistrations(today: DateTime(2026, 6, 15));
      expect((await db.select(db.transactions).get()).length, 6);

      // Edición "solo el monto" de un caller ingenuo (sin nextDueDate explícito):
      // la defensa del repo clampa el vencimiento después de la última ejecución
      // en vez de re-fecharlo al startDate (que re-materializaría los 6 meses).
      await rules.updateRule(
        id: ruleId,
        name: 'Arriendo',
        type: TransactionType.expense,
        amount: 1100000,
        categoryId: null,
        accountId: accId,
        frequency: RecurringFrequency.mensual,
        dayOfMonth: 1,
        startDate: DateTime(2026, 1, 1),
        endDate: null,
        isActive: true,
        autoRegister: true,
      );

      final created = await engine.runDueAutoRegistrations(
        today: DateTime(2026, 6, 15),
      );
      expect(created, 0); // nada que re-materializar
      expect((await db.select(db.transactions).get()).length, 6);
      final rule = (await db.select(db.recurringRules).get()).single;
      expect(rule.nextDueDate, DateTime(2026, 7, 1));
    },
  );

  test(
    'crear una regla con fin anterior al inicio nace pausada (sin zombi)',
    () async {
      final accId = await makeAccount();
      final ruleId = await rules.createRule(
        name: 'Sin sentido',
        type: TransactionType.expense,
        amount: 10000,
        accountId: accId,
        frequency: RecurringFrequency.mensual,
        startDate: DateTime(2026, 6, 15),
        endDate: DateTime(2026, 6, 10),
        autoRegister: false,
      );

      final rule = await (db.select(
        db.recurringRules,
      )..where((r) => r.id.equals(ruleId))).getSingle();
      expect(rule.isActive, isFalse);
    },
  );

  test(
    'auto-registro respeta endDate (no crea fuera de rango y desactiva)',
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

      final created = await engine.runDueAutoRegistrations(
        today: DateTime(2026, 6, 10),
      );
      expect(created, 2); // solo 1-ene y 1-feb

      final rule = (await db.select(db.recurringRules).get()).single;
      expect(rule.isActive, isFalse); // pasó endDate → desactivada
    },
  );

  // --- Reglas con cargo a TARJETA (v18) ---

  Future<int> makeCard({int balance = 0}) {
    return db
        .into(db.credits)
        .insert(
          CreditsCompanion.insert(
            type: CreditType.creditCard,
            name: 'Visa',
            currentBalance: balance,
            tasaEa: 0.28,
          ),
        );
  }

  Future<int> cardDebt(int id) async => (await (db.select(
    db.credits,
  )..where((c) => c.id.equals(id))).getSingle()).currentBalance;

  test('auto-registro con TARJETA: crea el gasto y sube la deuda', () async {
    final cardId = await makeCard();
    final ruleId = await rules.createRule(
      name: 'Netflix',
      type: TransactionType.expense,
      amount: 30000,
      creditId: cardId,
      frequency: RecurringFrequency.mensual,
      dayOfMonth: 15,
      startDate: today,
      autoRegister: true,
    );

    final created = await engine.runDueAutoRegistrations(today: today);
    expect(created, 1);

    final tx = (await db.select(db.transactions).get()).single;
    expect(tx.creditId, cardId);
    expect(tx.accountId, isNull);
    expect(tx.note, 'Recurrente: Netflix');

    // El gasto con tarjeta SUBE su deuda (no toca ninguna cuenta).
    expect(await cardDebt(cardId), 30000);

    final rule = await (db.select(
      db.recurringRules,
    )..where((r) => r.id.equals(ruleId))).getSingle();
    expect(rule.nextDueDate, DateTime(2026, 7, 15));
  });

  test('registerOnce con TARJETA: confirma una vez y no duplica', () async {
    final cardId = await makeCard(balance: 100000);
    await rules.createRule(
      name: 'Gimnasio',
      type: TransactionType.expense,
      amount: 80000,
      creditId: cardId,
      frequency: RecurringFrequency.mensual,
      dayOfMonth: 15,
      startDate: today,
      autoRegister: false,
    );
    final rule = (await db.select(db.recurringRules).get()).single;

    expect(
      await engine.registerOnce(rule, today: today),
      RegisterOnceResult.created,
    );
    expect(await cardDebt(cardId), 180000);

    // Doble tap con la MISMA regla en memoria: la concurrencia optimista lo
    // rechaza y la deuda no vuelve a subir.
    expect(
      await engine.registerOnce(rule, today: today),
      RegisterOnceResult.alreadyExecuted,
    );
    expect(await cardDebt(cardId), 180000);
  });

  test('registerOnce con la tarjeta borrada devuelve creditMissing', () async {
    final cardId = await makeCard();
    await rules.createRule(
      name: 'Huérfana',
      type: TransactionType.expense,
      amount: 10000,
      creditId: cardId,
      frequency: RecurringFrequency.mensual,
      dayOfMonth: 15,
      startDate: today,
    );
    final rule = (await db.select(db.recurringRules).get()).single;
    // Borrado a la brava (el repo lo bloquea; un respaldo raro podría traerlo).
    await db.customStatement('PRAGMA foreign_keys = OFF');
    await db.customStatement('DELETE FROM credits WHERE id = $cardId');

    expect(
      await engine.registerOnce(rule, today: today),
      RegisterOnceResult.creditMissing,
    );
    expect(await db.select(db.transactions).get(), isEmpty);
    // La regla NO se quemó: sigue vencida para cuando el usuario la reasigne.
    final after = (await db.select(db.recurringRules).get()).single;
    expect(after.nextDueDate, rule.nextDueDate);
  });

  test(
    'la fuente es exactamente una: cuenta O tarjeta, y tarjeta solo gasto',
    () async {
      final accId = await makeAccount();
      final cardId = await makeCard();

      expect(
        () => rules.createRule(
          name: 'Ambas',
          type: TransactionType.expense,
          amount: 1000,
          accountId: accId,
          creditId: cardId,
          frequency: RecurringFrequency.mensual,
          startDate: today,
        ),
        throwsArgumentError,
      );
      expect(
        () => rules.createRule(
          name: 'Ninguna',
          type: TransactionType.expense,
          amount: 1000,
          frequency: RecurringFrequency.mensual,
          startDate: today,
        ),
        throwsArgumentError,
      );
      expect(
        () => rules.createRule(
          name: 'Nómina a tarjeta',
          type: TransactionType.income,
          amount: 1000,
          creditId: cardId,
          frequency: RecurringFrequency.mensual,
          startDate: today,
        ),
        throwsArgumentError,
      );
    },
  );

  test(
    'dueAutoRegister incluye reglas de tarjeta (aunque esté saldada)',
    () async {
      final cardId = await makeCard();
      // Tarjeta saldada: sigue siendo usable (un consumo nuevo reabre deuda).
      await (db.update(db.credits)..where((c) => c.id.equals(cardId))).write(
        const CreditsCompanion(isPaid: Value(true)),
      );
      await rules.createRule(
        name: 'Spotify',
        type: TransactionType.expense,
        amount: 17000,
        creditId: cardId,
        frequency: RecurringFrequency.mensual,
        dayOfMonth: 15,
        startDate: today,
        autoRegister: true,
      );

      final created = await engine.runDueAutoRegistrations(today: today);
      expect(created, 1);
      expect(await cardDebt(cardId), 17000);
      // El consumo reabrió la tarjeta (deja de estar saldada).
      final card = await (db.select(
        db.credits,
      )..where((c) => c.id.equals(cardId))).getSingle();
      expect(card.isPaid, isFalse);
    },
  );
}
