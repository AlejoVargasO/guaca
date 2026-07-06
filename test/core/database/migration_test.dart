import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/categories_table.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/core/database/tables/recurring_rules_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';

/// "Rebaja" una BD recién creada (v17) a la forma FÍSICA real de una v11:
/// suelta TODAS las tablas y columnas de v12..v17, no solo las de la v12.
/// Sin esto, la tabla rebajada conservaba columnas post-v11
/// (installment_purchase_id, medio, linked_transaction_id) — un estado
/// imposible en una v11 real — y los tests no reproducían el "no such column"
/// con que el alterTable de la v12 reventaba la actualización de cualquier
/// instalación v3–v11 (auditoría final H2). Al reabrir, corre la cascada
/// completa onUpgrade(11, 17).
Future<void> downgradeToV11(AppDatabase db) async {
  await db.customStatement('PRAGMA foreign_keys = OFF');
  // Tablas posteriores a v11 (v17, v14, v13).
  await db.customStatement('DROP TABLE credit_payments');
  await db.customStatement('DROP TABLE net_worth_snapshots');
  await db.customStatement('DROP TABLE installment_purchases');
  // Columnas posteriores a v11 en transactions (v12, v13, v16).
  await db.customStatement('ALTER TABLE transactions DROP COLUMN credit_id');
  await db.customStatement('ALTER TABLE transactions DROP COLUMN to_credit_id');
  await db.customStatement(
    'ALTER TABLE transactions DROP COLUMN installment_purchase_id',
  );
  await db.customStatement('ALTER TABLE transactions DROP COLUMN medio');
  await db.customStatement(
    'ALTER TABLE transactions DROP COLUMN linked_transaction_id',
  );
  // Columnas posteriores a v11 en credits (v15) y accounts (v16).
  await db.customStatement('ALTER TABLE credits DROP COLUMN cuota_manejo');
  await db.customStatement(
    'ALTER TABLE credits DROP COLUMN cuota_manejo_next_charge',
  );
  await db.customStatement('ALTER TABLE accounts DROP COLUMN gmf_exempt');
  // recurring_rules a su forma física pre-v18 (v9..v17 no cambió).
  await rebuildRecurringRulesPreV18(db);
  await db.customStatement('PRAGMA user_version = 11');
}

/// Reconstruye `recurring_rules` con su forma FÍSICA pre-v18: `account_id`
/// NOT NULL y SIN `credit_id`. SQLite no puede reponer un NOT NULL con ALTER,
/// así que se recrea y se copian las filas. (Lección H2: probar la migración
/// contra la forma física real, no contra la compilada.)
Future<void> rebuildRecurringRulesPreV18(AppDatabase db) async {
  await db.customStatement('PRAGMA foreign_keys = OFF');
  await db.customStatement(
    'ALTER TABLE recurring_rules RENAME TO recurring_rules_old',
  );
  await db.customStatement('''
CREATE TABLE recurring_rules (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  name TEXT NOT NULL,
  type TEXT NOT NULL,
  amount INTEGER NOT NULL,
  category_id INTEGER REFERENCES categories (id),
  account_id INTEGER NOT NULL REFERENCES accounts (id),
  frequency TEXT NOT NULL,
  day_of_month INTEGER,
  start_date INTEGER NOT NULL,
  end_date INTEGER,
  is_active INTEGER NOT NULL DEFAULT 1,
  auto_register INTEGER NOT NULL DEFAULT 0,
  last_executed_date INTEGER,
  next_due_date INTEGER NOT NULL,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
)''');
  await db.customStatement('''
INSERT INTO recurring_rules
  SELECT id, name, type, amount, category_id, account_id, frequency,
         day_of_month, start_date, end_date, is_active, auto_register,
         last_executed_date, next_due_date, created_at, updated_at
  FROM recurring_rules_old''');
  await db.customStatement('DROP TABLE recurring_rules_old');
}

void main() {
  test('migración v3 → v4 crea la tabla budgets y conserva los datos', () async {
    final dir = Directory.systemTemp.createTempSync('guaca_mig_test');
    final file = File('${dir.path}/guaca.sqlite');

    try {
      // 1) Crea una base completa (onCreate, v4) y luego la "rebaja" a v3:
      //    eliminamos la tabla que introdujo la v4 y fijamos user_version = 3,
      //    para que al reabrir Drift crea que viene de la v3 y corra la migración.
      var db = AppDatabase(NativeDatabase(file));
      // Forzar apertura + sembrado de categorías por defecto (beforeOpen).
      final seeded = (await db.select(db.categories).get()).length;
      expect(seeded, greaterThan(0));
      await db.customStatement('DROP TABLE budgets');
      await db.customStatement('PRAGMA user_version = 3');
      await db.close();

      // 2) Reabre: Drift ve user_version=3 < schemaVersion=4 y ejecuta
      //    onUpgrade(3, 4) → createTable(budgets).
      db = AppDatabase(NativeDatabase(file));

      // Los datos de la v3 siguen ahí (no se perdieron en la migración).
      final categories = await db.select(db.categories).get();
      expect(categories.length, seeded);

      // Y la tabla budgets existe y es usable.
      final catId = categories.first.id;
      await db
          .into(db.budgets)
          .insert(
            BudgetsCompanion.insert(
              categoryId: catId,
              year: 2026,
              month: 6,
              monthlyLimit: 400000,
            ),
          );
      final budgets = await db.select(db.budgets).get();
      expect(budgets.length, 1);
      expect(budgets.first.monthlyLimit, 400000);

      await db.close();
    } finally {
      dir.deleteSync(recursive: true);
    }
  });

  test(
    'migración v4 → v5 crea las tablas de deudas y conserva los datos',
    () async {
      final dir = Directory.systemTemp.createTempSync('guaca_mig5_test');
      final file = File('${dir.path}/guaca.sqlite');

      try {
        // 1) Base completa (v5) → "rebajar" a v4: quitar las tablas de la v5 y
        //    fijar user_version = 4.
        var db = AppDatabase(NativeDatabase(file));
        final seeded = (await db.select(db.categories).get()).length;
        expect(seeded, greaterThan(0));
        await db.customStatement('DROP TABLE informal_debt_entries');
        await db.customStatement('DROP TABLE informal_debts');
        await db.customStatement('DROP TABLE credits');
        await db.customStatement('PRAGMA user_version = 4');
        await db.close();

        // 2) Reabrir: Drift corre onUpgrade(4, 5) → crea las tablas de deudas.
        db = AppDatabase(NativeDatabase(file));
        expect((await db.select(db.categories).get()).length, seeded);

        await db
            .into(db.credits)
            .insert(
              CreditsCompanion.insert(
                type: CreditType.loan,
                name: 'Préstamo',
                currentBalance: 1000000,
                tasaEa: 0.24,
              ),
            );
        expect((await db.select(db.credits).get()).length, 1);

        await db.close();
      } finally {
        dir.deleteSync(recursive: true);
      }
    },
  );

  test('migración v5 → v6 crea user_settings y conserva los datos', () async {
    final dir = Directory.systemTemp.createTempSync('guaca_mig6_test');
    final file = File('${dir.path}/guaca.sqlite');

    try {
      // 1) Base completa (v6) → "rebajar" a v5: quitar la tabla de la v6 y fijar
      //    user_version = 5.
      var db = AppDatabase(NativeDatabase(file));
      final seeded = (await db.select(db.categories).get()).length;
      expect(seeded, greaterThan(0));
      await db.customStatement('DROP TABLE user_settings');
      await db.customStatement('PRAGMA user_version = 5');
      await db.close();

      // 2) Reabrir: Drift corre onUpgrade(5, 6) → crea user_settings.
      db = AppDatabase(NativeDatabase(file));
      expect((await db.select(db.categories).get()).length, seeded);

      await db
          .into(db.userSettings)
          .insert(
            UserSettingsCompanion.insert(
              key: 'income.monthly',
              value: '2500000',
            ),
          );
      final settings = await db.select(db.userSettings).get();
      expect(settings.length, 1);
      expect(settings.first.value, '2500000');

      await db.close();
    } finally {
      dir.deleteSync(recursive: true);
    }
  });

  test(
    'migración v6 → v7 agrega piso del mínimo y modalidad al crédito',
    () async {
      final dir = Directory.systemTemp.createTempSync('guaca_mig7_test');
      final file = File('${dir.path}/guaca.sqlite');

      try {
        var db = AppDatabase(NativeDatabase(file));
        await db.select(db.categories).get(); // fuerza onCreate/seed
        // "Rebajar" a v6: quitar las columnas que introdujo la v7 y fijar version.
        await db.customStatement(
          'ALTER TABLE credits DROP COLUMN min_payment_floor',
        );
        await db.customStatement('ALTER TABLE credits DROP COLUMN modality');
        await db.customStatement('PRAGMA user_version = 6');
        await db.close();

        // Reabrir: onUpgrade(6, 7) añade de nuevo las columnas.
        db = AppDatabase(NativeDatabase(file));
        await db
            .into(db.credits)
            .insert(
              CreditsCompanion.insert(
                type: CreditType.creditCard,
                name: 'Visa',
                currentBalance: 1000000,
                tasaEa: 0.32,
                minPaymentFloor: const Value(50000),
                modality: const Value(CreditModality.bajoMonto),
              ),
            );
        final c = (await db.select(db.credits).get()).single;
        expect(c.minPaymentFloor, 50000);
        expect(c.modality, CreditModality.bajoMonto);

        await db.close();
      } finally {
        dir.deleteSync(recursive: true);
      }
    },
  );

  test(
    'migración v7 → v8 agrega to_account_id (transferencias) y conserva datos',
    () async {
      final dir = Directory.systemTemp.createTempSync('guaca_mig8_test');
      final file = File('${dir.path}/guaca.sqlite');

      try {
        var db = AppDatabase(NativeDatabase(file));
        await db.select(db.categories).get(); // fuerza onCreate/seed
        // Datos de usuario previos a la migración (un gasto que debe conservarse).
        final accId = await db
            .into(db.accounts)
            .insert(
              AccountsCompanion.insert(
                name: 'Efectivo',
                type: AccountType.efectivo,
              ),
            );
        await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                type: TransactionType.expense,
                amount: 5000,
                accountId: Value(accId),
                date: DateTime(2026, 6, 1),
              ),
            );

        // "Rebajar" a v7: quitar la columna de la v8 y fijar version. Las FKs se
        // apagan para poder soltar una columna referenciada (igual que durante una
        // migración real, donde van apagadas).
        await db.customStatement('PRAGMA foreign_keys = OFF');
        await db.customStatement(
          'ALTER TABLE transactions DROP COLUMN to_account_id',
        );
        await db.customStatement('PRAGMA user_version = 7');
        await db.close();

        // Reabrir: onUpgrade(7, 8) añade de nuevo to_account_id (nullable).
        db = AppDatabase(NativeDatabase(file));

        // El movimiento previo sigue ahí, con to_account_id NULL.
        final txs = await db.select(db.transactions).get();
        expect(txs.length, 1);
        expect(txs.single.toAccountId, isNull);

        // Y se puede registrar una transferencia con destino no nulo.
        final destId = await db
            .into(db.accounts)
            .insert(
              AccountsCompanion.insert(
                name: 'Nequi',
                type: AccountType.billetera,
              ),
            );
        final transferId = await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                type: TransactionType.transfer,
                amount: 20000,
                accountId: Value(accId),
                toAccountId: Value(destId),
                date: DateTime(2026, 6, 2),
              ),
            );

        // El constraint SET NULL quedó PERSISTIDO en la base migrada (no solo en
        // instalaciones nuevas): con las FKs activas en runtime, borrar la cuenta
        // destino pone to_account_id en NULL en vez de fallar o dejar huérfano.
        await db.customStatement('DELETE FROM accounts WHERE id = $destId');
        final transfer = (await (db.select(
          db.transactions,
        )..where((t) => t.id.equals(transferId))).get()).single;
        expect(transfer.toAccountId, isNull);

        await db.close();
      } finally {
        dir.deleteSync(recursive: true);
      }
    },
  );

  test(
    'migración v8 → v9 crea recurring_rules + recipient_name y conserva datos',
    () async {
      final dir = Directory.systemTemp.createTempSync('guaca_mig9_test');
      final file = File('${dir.path}/guaca.sqlite');

      try {
        var db = AppDatabase(NativeDatabase(file));
        await db.select(db.categories).get(); // fuerza onCreate/seed
        final accId = await db
            .into(db.accounts)
            .insert(
              AccountsCompanion.insert(
                name: 'Efectivo',
                type: AccountType.efectivo,
              ),
            );
        // Un gasto previo que debe conservarse tras migrar.
        await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                type: TransactionType.expense,
                amount: 5000,
                accountId: Value(accId),
                date: DateTime(2026, 6, 1),
              ),
            );

        // "Rebajar" a v8: soltar la tabla y la columna que introdujo la v9 (FKs
        // apagadas, igual que durante una migración real).
        await db.customStatement('PRAGMA foreign_keys = OFF');
        await db.customStatement('DROP TABLE recurring_rules');
        await db.customStatement(
          'ALTER TABLE transactions DROP COLUMN recipient_name',
        );
        await db.customStatement('PRAGMA user_version = 8');
        await db.close();

        // Reabrir: onUpgrade(8, 9) crea recurring_rules y añade recipient_name.
        db = AppDatabase(NativeDatabase(file));

        // El gasto previo sigue ahí, con recipient_name NULL.
        final txs = await db.select(db.transactions).get();
        expect(txs.length, 1);
        expect(txs.single.recipientName, isNull);

        // La tabla recurring_rules existe y es usable.
        await db
            .into(db.recurringRules)
            .insert(
              RecurringRulesCompanion.insert(
                name: 'Arriendo',
                type: TransactionType.expense,
                amount: 1200000,
                accountId: Value(accId),
                frequency: RecurringFrequency.mensual,
                startDate: DateTime(2026, 7, 1),
                nextDueDate: DateTime(2026, 7, 1),
              ),
            );
        final rules = await db.select(db.recurringRules).get();
        expect(rules.length, 1);
        expect(rules.single.name, 'Arriendo');
        expect(rules.single.isActive, isTrue); // default

        // Y un gasto puede llevar recipientName (pago a un tercero).
        await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                type: TransactionType.expense,
                amount: 30000,
                accountId: Value(accId),
                date: DateTime(2026, 6, 3),
                recipientName: const Value('Juan'),
              ),
            );
        final withRecipient = await (db.select(
          db.transactions,
        )..where((t) => t.recipientName.isNotNull())).get();
        expect(withRecipient.single.recipientName, 'Juan');

        await db.close();
      } finally {
        dir.deleteSync(recursive: true);
      }
    },
  );

  test(
    'migración v9 → v10 agrega la columna bucket a categories y conserva datos',
    () async {
      final dir = Directory.systemTemp.createTempSync('guaca_mig10_test');
      final file = File('${dir.path}/guaca.sqlite');

      try {
        var db = AppDatabase(NativeDatabase(file));
        final seeded =
            (await db.select(db.categories).get()).length; // onCreate/seed
        expect(seeded, greaterThan(0));

        // "Rebajar" a v9: soltar la columna que introdujo la v10 y fijar versión
        // (FKs apagadas, igual que en una migración real).
        await db.customStatement('PRAGMA foreign_keys = OFF');
        await db.customStatement('ALTER TABLE categories DROP COLUMN bucket');
        await db.customStatement('PRAGMA user_version = 9');
        await db.close();

        // Reabrir: onUpgrade(9, 10) añade categories.bucket.
        db = AppDatabase(NativeDatabase(file));

        // Las categorías previas siguen ahí. El backfill de la v10 les puso su
        // cubo por defecto a las sembradas que venían en NULL (igual que una
        // instalación nueva), para que la feature no nazca vacía al actualizar.
        final cats = await db.select(db.categories).get();
        expect(cats.length, seeded);
        final mercado = cats.firstWhere(
          (c) => c.kind == CategoryKind.expense && c.name == 'Mercado',
        );
        expect(mercado.bucket, CategoryBucket.need); // backfill aplicado
        final otros = cats.firstWhere(
          (c) => c.kind == CategoryKind.expense && c.name == 'Otros',
        );
        expect(otros.bucket, isNull); // "Otros" se deja sin clasificar
        final salario = cats.firstWhere((c) => c.kind == CategoryKind.income);
        expect(salario.bucket, isNull); // los ingresos no usan cubo

        // Y una categoría nueva puede guardar y leer su bucket.
        await db
            .into(db.categories)
            .insert(
              CategoriesCompanion.insert(
                name: 'Arriendo fijo',
                kind: CategoryKind.expense,
                icon: 'arriendo',
                color: 0xFF6D4C41,
                bucket: const Value(CategoryBucket.need),
              ),
            );
        final saved = await (db.select(
          db.categories,
        )..where((c) => c.name.equals('Arriendo fijo'))).getSingle();
        expect(saved.bucket, CategoryBucket.need);

        await db.close();
      } finally {
        dir.deleteSync(recursive: true);
      }
    },
  );

  test('migración v10 → v11 crea la tabla goals y conserva los datos', () async {
    final dir = Directory.systemTemp.createTempSync('guaca_mig11_test');
    final file = File('${dir.path}/guaca.sqlite');

    try {
      var db = AppDatabase(NativeDatabase(file));
      final seeded = (await db.select(db.categories).get()).length;
      expect(seeded, greaterThan(0));

      // "Rebajar" a v10: soltar la tabla que introdujo la v11 y fijar versión.
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await db.customStatement('DROP TABLE goals');
      await db.customStatement('PRAGMA user_version = 10');
      await db.close();

      // Reabrir: onUpgrade(10, 11) crea goals.
      db = AppDatabase(NativeDatabase(file));

      // Los datos previos siguen ahí.
      expect((await db.select(db.categories).get()).length, seeded);

      // La tabla goals existe y es usable, con sus defaults.
      await db
          .into(db.goals)
          .insert(GoalsCompanion.insert(name: 'Viaje', targetAmount: 5000000));
      final goals = await db.select(db.goals).get();
      expect(goals.length, 1);
      expect(goals.single.name, 'Viaje');
      expect(goals.single.archived, isFalse);
      expect(goals.single.deadline, isNull);

      // El FK accountId con ON DELETE SET NULL quedó PERSISTIDO tras migrar:
      // borrar la cuenta de ahorro ligada no lanza y deja la meta sin cuenta
      // (deleteAccount confía en este constraint, no toca goals a mano).
      final accId = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(name: 'Ahorros', type: AccountType.ahorro),
          );
      final goalId = await db
          .into(db.goals)
          .insert(
            GoalsCompanion.insert(
              name: 'Carro',
              targetAmount: 10000000,
              accountId: Value(accId),
            ),
          );
      await (db.delete(db.accounts)..where((a) => a.id.equals(accId))).go();
      final survived = await (db.select(
        db.goals,
      )..where((g) => g.id.equals(goalId))).getSingle();
      expect(survived.accountId, isNull); // SET NULL disparó

      await db.close();
    } finally {
      dir.deleteSync(recursive: true);
    }
  });

  test(
    'migración v11 → v12: accountId pasa a nullable y agrega credit_id/to_credit_id',
    () async {
      final dir = Directory.systemTemp.createTempSync('guaca_mig12_test');
      final file = File('${dir.path}/guaca.sqlite');

      AppDatabase openDb() => AppDatabase(NativeDatabase(file));

      try {
        var db = openDb();
        await db.select(db.categories).get(); // fuerza onCreate/seed
        // Datos previos a la migración: una cuenta y un gasto CON cuenta (lo normal
        // antes de la unificación N36/N37), que deben sobrevivir intactos.
        final accId = await db
            .into(db.accounts)
            .insert(
              AccountsCompanion.insert(
                name: 'Efectivo',
                type: AccountType.efectivo,
              ),
            );
        await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                type: TransactionType.expense,
                amount: 5000,
                accountId: Value(accId),
                date: DateTime(2026, 6, 1),
              ),
            );

        // "Rebajar" a la forma física real de una v11 (ver downgradeToV11).
        await downgradeToV11(db);
        await db.close();

        // Reabrir: onUpgrade(11, 17) corre la CASCADA completa; el paso v12
        // recrea `transactions` con accountId NULLABLE + credit_id/to_credit_id
        // (alterTable+TableMigration copia los datos 1:1) sin intentar leer de la
        // tabla vieja columnas de pasos posteriores (auditoría final H2).
        db = openDb();

        // El gasto previo sigue ahí: accountId intacto, las FK nuevas en NULL.
        final txs = await db.select(db.transactions).get();
        expect(txs.length, 1);
        expect(txs.single.accountId, accId);
        expect(txs.single.creditId, isNull);
        expect(txs.single.toCreditId, isNull);

        // Un gasto AHORA puede ir sin cuenta, cargado a una tarjeta-Credit
        // (accountId NULL + creditId): prueba que el NOT NULL se relajó de verdad.
        final cardId = await db
            .into(db.credits)
            .insert(
              CreditsCompanion.insert(
                type: CreditType.creditCard,
                name: 'Visa',
                currentBalance: 0,
                tasaEa: 0.28,
              ),
            );
        final cardExpenseId = await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                type: TransactionType.expense,
                amount: 80000,
                // accountId omitido → NULL (un gasto con tarjeta no tiene cuenta).
                creditId: Value(cardId),
                date: DateTime(2026, 6, 2),
              ),
            );
        final cardExpense = (await (db.select(
          db.transactions,
        )..where((t) => t.id.equals(cardExpenseId))).get()).single;
        expect(cardExpense.accountId, isNull);
        expect(cardExpense.creditId, cardId);

        // El FK SET NULL de to_credit_id quedó PERSISTIDO tras migrar: un pago a una
        // tarjeta que luego se borra conserva su cuenta de origen (to_credit_id → NULL),
        // igual que to_account_id. Con las FKs activas en runtime.
        final card2 = await db
            .into(db.credits)
            .insert(
              CreditsCompanion.insert(
                type: CreditType.creditCard,
                name: 'Mastercard',
                currentBalance: 100000,
                tasaEa: 0.28,
              ),
            );
        final paymentId = await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                type: TransactionType.transfer,
                amount: 50000,
                accountId: Value(accId),
                toCreditId: Value(card2),
                date: DateTime(2026, 6, 3),
              ),
            );
        await db.customStatement('DELETE FROM credits WHERE id = $card2');
        final payment = (await (db.select(
          db.transactions,
        )..where((t) => t.id.equals(paymentId))).get()).single;
        expect(payment.toCreditId, isNull); // SET NULL disparó
        expect(payment.accountId, accId); // conserva el origen
        // (El FK RESTRICT de credit_id —no se puede borrar una tarjeta con gastos—
        // se verifica en el test del repositorio con BD en memoria, en el sub-paso
        // 3: provocar ese error de SQLite aquí dejaría el archivo bloqueado en
        // Windows.)

        await db.close();
      } finally {
        dir.deleteSync(recursive: true);
      }
    },
  );

  test(
    'migración v11 → v12 (2b): una cuenta-tarjeta se vuelve Credit y reasigna sus movimientos',
    () async {
      final dir = Directory.systemTemp.createTempSync('guaca_mig12b_test');
      final file = File('${dir.path}/guaca.sqlite');

      AppDatabase openDb() => AppDatabase(NativeDatabase(file));

      try {
        var db = openDb();
        await db.select(db.categories).get(); // fuerza onCreate/seed
        // Una cuenta normal (banco) y una cuenta-tarjeta heredada con deuda.
        final bankId = await db
            .into(db.accounts)
            .insert(
              AccountsCompanion.insert(
                name: 'Banco',
                type: AccountType.cuentaBancaria,
                balance: const Value(500000),
              ),
            );
        final cardAccId = await db
            .into(db.accounts)
            .insert(
              AccountsCompanion.insert(
                name: 'Visa',
                type: AccountType.tarjetaCredito,
                balance: const Value(300000),
              ), // deuda $300.000
            );
        // Un gasto cargado a la cuenta-tarjeta y un pago a ella desde el banco.
        await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                type: TransactionType.expense,
                amount: 120000,
                accountId: Value(cardAccId),
                date: DateTime(2026, 6, 1),
              ),
            );
        await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                type: TransactionType.transfer,
                amount: 80000,
                accountId: Value(bankId),
                toAccountId: Value(cardAccId),
                date: DateTime(2026, 6, 2),
              ),
            );
        // Un avance de efectivo: transfer DESDE la cuenta-tarjeta hacia el banco.
        await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                type: TransactionType.transfer,
                amount: 40000,
                accountId: Value(cardAccId), // origen: la cuenta-tarjeta
                toAccountId: Value(bankId),
                date: DateTime(2026, 6, 3),
              ),
            );

        // "Rebajar" a la forma física real de una v11 (ver downgradeToV11).
        await downgradeToV11(db);
        await db.close();

        // Reabrir: onUpgrade(11, 12) corre 2a (recrea) + 2b (migra la tarjeta).
        db = openDb();

        // La cuenta-tarjeta ya no existe; el banco sigue; ninguna cuenta es tarjeta.
        final accounts = await db.select(db.accounts).get();
        expect(accounts.any((a) => a.id == cardAccId), isFalse);
        expect(accounts.any((a) => a.id == bankId), isTrue);
        expect(
          accounts.any((a) => a.type == AccountType.tarjetaCredito),
          isFalse,
        );

        // Se creó un Credit (tarjeta) con la deuda de la cuenta-tarjeta.
        final credits = await db.select(db.credits).get();
        final card = credits.singleWhere((c) => c.name == 'Visa');
        expect(card.type, CreditType.creditCard);
        expect(card.currentBalance, 300000);
        expect(card.isPaid, isFalse);

        final txs = await db.select(db.transactions).get();
        // El gasto se reasignó a la tarjeta (creditId), sin cuenta.
        final gasto = txs.singleWhere((t) => t.type == TransactionType.expense);
        expect(gasto.accountId, isNull);
        expect(gasto.creditId, card.id);
        // El pago (banco → tarjeta) conserva su origen y su destino pasa a la tarjeta.
        final pago = txs.singleWhere((t) => t.toCreditId != null);
        expect(pago.accountId, bankId);
        expect(pago.toAccountId, isNull);
        expect(pago.toCreditId, card.id);
        // El avance (tarjeta → banco) reasigna su ORIGEN a la tarjeta (creditId).
        final avance = txs.singleWhere(
          (t) => t.type == TransactionType.transfer && t.toCreditId == null,
        );
        expect(avance.accountId, isNull);
        expect(avance.creditId, card.id);
        expect(avance.toAccountId, bankId);

        await db.close();
      } finally {
        dir.deleteSync(recursive: true);
      }
    },
  );

  test(
    'migración v12 → v13 crea installment_purchases + installment_purchase_id y conserva datos',
    () async {
      final dir = Directory.systemTemp.createTempSync('guaca_mig13_test');
      final file = File('${dir.path}/guaca.sqlite');

      AppDatabase openDb() => AppDatabase(NativeDatabase(file));

      try {
        var db = openDb();
        await db.select(db.categories).get(); // fuerza onCreate/seed
        // Datos previos a la migración: una cuenta y un gasto, que deben sobrevivir
        // intactos (con installment_purchase_id NULL).
        final accId = await db
            .into(db.accounts)
            .insert(
              AccountsCompanion.insert(
                name: 'Efectivo',
                type: AccountType.efectivo,
              ),
            );
        await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                type: TransactionType.expense,
                amount: 5000,
                accountId: Value(accId),
                date: DateTime(2026, 6, 1),
              ),
            );

        // "Rebajar" a v12: soltar la columna y la tabla que introdujo la v13 y fijar
        // la versión (FKs apagadas, igual que durante una migración real).
        await db.customStatement('PRAGMA foreign_keys = OFF');
        await db.customStatement(
          'ALTER TABLE transactions DROP COLUMN installment_purchase_id',
        );
        await db.customStatement('DROP TABLE installment_purchases');
        await db.customStatement('PRAGMA user_version = 12');
        await db.close();

        // Reabrir: onUpgrade(12, 13) crea installment_purchases y añade la columna.
        db = openDb();

        // El gasto previo sigue ahí, con installment_purchase_id NULL.
        final txs = await db.select(db.transactions).get();
        expect(txs.length, 1);
        expect(txs.single.installmentPurchaseId, isNull);

        // La tabla installment_purchases existe y es usable, con sus defaults.
        final cardId = await db
            .into(db.credits)
            .insert(
              CreditsCompanion.insert(
                type: CreditType.creditCard,
                name: 'Visa',
                currentBalance: 0,
                tasaEa: 0.28,
              ),
            );
        final planId = await db
            .into(db.installmentPurchases)
            .insert(
              InstallmentPurchasesCompanion.insert(
                creditId: cardId,
                description: 'Nevera',
                principal: 1200000,
                installments: 12,
                purchaseDate: DateTime(2026, 6, 10),
              ),
            );
        final plan = (await db.select(db.installmentPurchases).get()).single;
        expect(plan.description, 'Nevera');
        expect(plan.installmentsPaid, 0); // default
        expect(plan.tasaEa, 0); // default (MSI)
        expect(plan.isSettled, isFalse); // default

        // Un gasto puede llevar installment_purchase_id (una cuota del plan).
        final cuotaId = await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                type: TransactionType.expense,
                amount: 100000,
                accountId: Value(accId),
                installmentPurchaseId: Value(planId),
                date: DateTime(2026, 6, 10),
              ),
            );
        final cuota = (await (db.select(
          db.transactions,
        )..where((t) => t.id.equals(cuotaId))).get()).single;
        expect(cuota.installmentPurchaseId, planId);

        // El FK SET NULL quedó PERSISTIDO tras migrar: borrar el plan deja la cuota
        // como gasto categorizado normal (installment_purchase_id → NULL), igual
        // que to_credit_id. Con las FKs activas en runtime.
        await db.customStatement(
          'DELETE FROM installment_purchases WHERE id = $planId',
        );
        final orphan = (await (db.select(
          db.transactions,
        )..where((t) => t.id.equals(cuotaId))).get()).single;
        expect(orphan.installmentPurchaseId, isNull); // SET NULL disparó
        expect(orphan.accountId, accId); // conserva la cuenta

        await db.close();
      } finally {
        dir.deleteSync(recursive: true);
      }
    },
  );

  test(
    'migración v13 → v14 crea net_worth_snapshots y conserva los datos',
    () async {
      final dir = Directory.systemTemp.createTempSync('guaca_mig14_test');
      final file = File('${dir.path}/guaca.sqlite');

      try {
        var db = AppDatabase(NativeDatabase(file));
        final seeded = (await db.select(db.categories).get()).length;
        expect(seeded, greaterThan(0));

        // "Rebajar" a v13: soltar la tabla que introdujo la v14 y fijar versión.
        await db.customStatement('PRAGMA foreign_keys = OFF');
        await db.customStatement('DROP TABLE net_worth_snapshots');
        await db.customStatement('PRAGMA user_version = 13');
        await db.close();

        // Reabrir: onUpgrade(13, 14) crea net_worth_snapshots.
        db = AppDatabase(NativeDatabase(file));
        expect((await db.select(db.categories).get()).length, seeded);

        // La tabla existe y es usable, con su UNIQUE(month).
        await db
            .into(db.netWorthSnapshots)
            .insert(
              NetWorthSnapshotsCompanion.insert(
                month: DateTime(2026, 6),
                netWorth: 1430000,
              ),
            );
        final snaps = await db.select(db.netWorthSnapshots).get();
        expect(snaps.length, 1);
        expect(snaps.single.netWorth, 1430000);

        await db.close();
      } finally {
        dir.deleteSync(recursive: true);
      }
    },
  );

  test(
    'migración v14 → v15 agrega la cuota de manejo y siembra "Comisiones y cargos"',
    () async {
      final dir = Directory.systemTemp.createTempSync('guaca_mig15_test');
      final file = File('${dir.path}/guaca.sqlite');

      try {
        var db = AppDatabase(NativeDatabase(file));
        final seeded =
            (await db.select(db.categories).get()).length; // onCreate/seed
        expect(seeded, greaterThan(0));
        // Una instalación nueva ya trae la categoría de cargos en el catálogo.
        expect(
          (await (db.select(
            db.categories,
          )..where((c) => c.name.equals('Comisiones y cargos'))).get()).length,
          1,
        );

        // "Rebajar" a v14: soltar las columnas de la v15 y BORRAR la categoría nueva
        // (simula una instalación vieja que no la tenía), y fijar versión.
        await db.customStatement('PRAGMA foreign_keys = OFF');
        await db.customStatement(
          'ALTER TABLE credits DROP COLUMN cuota_manejo',
        );
        await db.customStatement(
          'ALTER TABLE credits DROP COLUMN cuota_manejo_next_charge',
        );
        await db.customStatement(
          "DELETE FROM categories WHERE name = 'Comisiones y cargos'",
        );
        await db.customStatement('PRAGMA user_version = 14');
        await db.close();

        // Reabrir: onUpgrade(14, 15) añade las columnas y siembra la categoría.
        db = AppDatabase(NativeDatabase(file));

        // El resto de categorías sigue ahí (no se duplicó el catálogo).
        expect((await db.select(db.categories).get()).length, seeded);
        // La categoría "Comisiones y cargos" se sembró para quien actualiza.
        final fee = await (db.select(
          db.categories,
        )..where((c) => c.name.equals('Comisiones y cargos'))).get();
        expect(fee.length, 1);
        expect(fee.single.bucket, CategoryBucket.need);
        expect(fee.single.isDefault, isTrue);

        // Una tarjeta puede guardar y leer su cuota de manejo + próximo cobro.
        final cardId = await db
            .into(db.credits)
            .insert(
              CreditsCompanion.insert(
                type: CreditType.creditCard,
                name: 'Visa',
                currentBalance: 800000,
                tasaEa: 0.28,
                cuotaManejo: const Value(35000),
                cuotaManejoNextCharge: Value(DateTime(2026, 7, 15)),
              ),
            );
        final c = await (db.select(
          db.credits,
        )..where((x) => x.id.equals(cardId))).getSingle();
        expect(c.cuotaManejo, 35000);
        expect(c.cuotaManejoNextCharge, DateTime(2026, 7, 15));

        await db.close();
      } finally {
        dir.deleteSync(recursive: true);
      }
    },
  );

  test(
    'migración v15 → v16 agrega gmf_exempt/medio/linked y siembra gmf.rate',
    () async {
      final dir = Directory.systemTemp.createTempSync('guaca_mig16_test');
      final file = File('${dir.path}/guaca.sqlite');

      try {
        var db = AppDatabase(NativeDatabase(file));
        await db.select(db.categories).get(); // onCreate/seed
        // Una instalación nueva ya trae la tasa del 4×1000.
        expect(
          (await (db.select(
            db.financialParameters,
          )..where((p) => p.key.equals('gmf.rate'))).get()).length,
          1,
        );

        // "Rebajar" a v15: soltar las columnas de la v16, borrar el parámetro nuevo
        // y fijar la versión (FKs apagadas, igual que en una migración real).
        await db.customStatement('PRAGMA foreign_keys = OFF');
        await db.customStatement('ALTER TABLE accounts DROP COLUMN gmf_exempt');
        await db.customStatement('ALTER TABLE transactions DROP COLUMN medio');
        await db.customStatement(
          'ALTER TABLE transactions DROP COLUMN linked_transaction_id',
        );
        await db.customStatement(
          "DELETE FROM financial_parameters WHERE key = 'gmf.rate'",
        );
        await db.customStatement('PRAGMA user_version = 15');
        await db.close();

        // Reabrir: onUpgrade(15, 16) añade las columnas y siembra gmf.rate.
        db = AppDatabase(NativeDatabase(file));

        final gmf = await (db.select(
          db.financialParameters,
        )..where((p) => p.key.equals('gmf.rate'))).getSingle();
        expect(gmf.value, 0.004);

        // Una cuenta de ahorro puede marcarse exenta.
        final accId = await db
            .into(db.accounts)
            .insert(
              AccountsCompanion.insert(
                name: 'Ahorros',
                type: AccountType.ahorro,
                gmfExempt: const Value(true),
              ),
            );
        final a = await (db.select(
          db.accounts,
        )..where((x) => x.id.equals(accId))).getSingle();
        expect(a.gmfExempt, isTrue);

        // Un movimiento puede llevar medio y un costo ligado puede apuntar a otro.
        final parentId = await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                type: TransactionType.transfer,
                amount: 100000,
                accountId: Value(accId),
                date: DateTime(2026, 6, 1),
                medio: const Value('Bre-B'),
              ),
            );
        final costId = await db
            .into(db.transactions)
            .insert(
              TransactionsCompanion.insert(
                type: TransactionType.expense,
                amount: 400,
                accountId: Value(accId),
                date: DateTime(2026, 6, 1),
                note: const Value('4×1000'),
                linkedTransactionId: Value(parentId),
              ),
            );
        final cost = await (db.select(
          db.transactions,
        )..where((x) => x.id.equals(costId))).getSingle();
        expect(cost.linkedTransactionId, parentId);

        // El SetNull del FK quedó persistido: borrar el padre deja el costo huérfano
        // (link en NULL) en vez de fallar (la cascada real la hace el repo).
        await db.customStatement(
          'DELETE FROM transactions WHERE id = $parentId',
        );
        final orphan = await (db.select(
          db.transactions,
        )..where((x) => x.id.equals(costId))).getSingle();
        expect(orphan.linkedTransactionId, isNull);

        await db.close();
      } finally {
        dir.deleteSync(recursive: true);
      }
    },
  );

  test('migración v16 → v17 crea credit_payments y conserva los datos', () async {
    final dir = Directory.systemTemp.createTempSync('guaca_mig17_test');
    final file = File('${dir.path}/guaca.sqlite');

    try {
      var db = AppDatabase(NativeDatabase(file));
      final seeded = (await db.select(db.categories).get()).length;
      expect(seeded, greaterThan(0));

      // "Rebajar" a v16: soltar la tabla que introdujo la v17 y fijar versión.
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await db.customStatement('DROP TABLE credit_payments');
      await db.customStatement('PRAGMA user_version = 16');
      await db.close();

      // Reabrir: onUpgrade(16, 17) crea credit_payments.
      db = AppDatabase(NativeDatabase(file));
      expect((await db.select(db.categories).get()).length, seeded);

      // La tabla existe y es usable: un pago con su desglose.
      final accId = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'Banco',
              type: AccountType.cuentaBancaria,
            ),
          );
      final cardId = await db
          .into(db.credits)
          .insert(
            CreditsCompanion.insert(
              type: CreditType.creditCard,
              name: 'Visa',
              currentBalance: 500000,
              tasaEa: 0.28,
            ),
          );
      final txId = await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              type: TransactionType.transfer,
              amount: 100000,
              accountId: Value(accId),
              toCreditId: Value(cardId),
              date: DateTime(2026, 7, 1),
            ),
          );
      await db
          .into(db.creditPayments)
          .insert(
            CreditPaymentsCompanion.insert(
              creditId: cardId,
              transactionId: txId,
              amount: 100000,
              interestPortion: 10000,
              balanceBefore: 500000,
              paidAt: DateTime(2026, 7, 1),
            ),
          );
      final rows = await db.select(db.creditPayments).get();
      expect(rows.length, 1);
      expect(rows.single.interestPortion, 10000);

      // El CASCADE del FK quedó PERSISTIDO tras migrar: borrar el pago se lleva
      // su desglose (con las FKs activas en runtime), sin fallar ni dejar
      // huérfanos.
      await db.customStatement('DELETE FROM transactions WHERE id = $txId');
      expect(await db.select(db.creditPayments).get(), isEmpty);

      await db.close();
    } finally {
      dir.deleteSync(recursive: true);
    }
  });

  test('migración v17 → v18: recurring_rules gana credit_id y account_id '
      'nullable, conservando las reglas', () async {
    final dir = Directory.systemTemp.createTempSync('guaca_mig18_test');
    final file = File('${dir.path}/guaca.sqlite');

    try {
      // 1) Base completa (v18) con una cuenta y una regla clásica; luego se
      //    rebaja recurring_rules a su forma FÍSICA v17 (account_id NOT NULL,
      //    sin credit_id) y user_version = 17.
      var db = AppDatabase(NativeDatabase(file));
      final accId = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'Banco',
              type: AccountType.cuentaBancaria,
            ),
          );
      await db
          .into(db.recurringRules)
          .insert(
            RecurringRulesCompanion.insert(
              name: 'Arriendo',
              type: TransactionType.expense,
              amount: 1200000,
              accountId: Value(accId),
              frequency: RecurringFrequency.mensual,
              startDate: DateTime(2026, 7, 1),
              nextDueDate: DateTime(2026, 7, 1),
            ),
          );
      await rebuildRecurringRulesPreV18(db);
      await db.customStatement('PRAGMA user_version = 17');
      await db.close();

      // 2) Reabrir: onUpgrade(17, 18) recrea la tabla (alterTable con columnas
      //    calculadas contra el esquema físico — lección H2).
      db = AppDatabase(NativeDatabase(file));

      // La regla clásica sobrevivió intacta.
      final rules = await db.select(db.recurringRules).get();
      expect(rules.length, 1);
      expect(rules.single.name, 'Arriendo');
      expect(rules.single.accountId, accId);
      expect(rules.single.creditId, isNull);

      // Y ya se puede crear una regla con cargo a TARJETA (sin cuenta).
      final cardId = await db
          .into(db.credits)
          .insert(
            CreditsCompanion.insert(
              type: CreditType.creditCard,
              name: 'Visa',
              currentBalance: 0,
              tasaEa: 0.28,
            ),
          );
      await db
          .into(db.recurringRules)
          .insert(
            RecurringRulesCompanion.insert(
              name: 'Netflix',
              type: TransactionType.expense,
              amount: 30000,
              creditId: Value(cardId),
              frequency: RecurringFrequency.mensual,
              startDate: DateTime(2026, 7, 5),
              nextDueDate: DateTime(2026, 7, 5),
            ),
          );
      final all = await db.select(db.recurringRules).get();
      expect(all.length, 2);
      expect(all.last.creditId, cardId);
      expect(all.last.accountId, isNull);

      await db.close();
    } finally {
      dir.deleteSync(recursive: true);
    }
  });

  test('migración v18 → v19 agrega la rentabilidad a las cuentas', () async {
    final dir = Directory.systemTemp.createTempSync('guaca_mig19_test');
    final file = File('${dir.path}/guaca.sqlite');

    try {
      var db = AppDatabase(NativeDatabase(file));
      final plainId = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'Efectivo',
              type: AccountType.efectivo,
            ),
          );
      // "Rebajar" a v18: quitar la columna de la v19 y fijar la versión.
      await db.customStatement(
        'ALTER TABLE accounts DROP COLUMN interest_rate_ea',
      );
      await db.customStatement('PRAGMA user_version = 18');
      await db.close();

      // Reabrir: onUpgrade(18, 19) añade la columna de nuevo.
      db = AppDatabase(NativeDatabase(file));

      // La cuenta vieja quedó sin tasa (no rinde) y sigue intacta.
      final plain = await (db.select(
        db.accounts,
      )..where((a) => a.id.equals(plainId))).getSingle();
      expect(plain.interestRateEa, isNull);
      expect(plain.name, 'Efectivo');

      // Y ya se puede crear una cuenta que rinde — incluido el tipo CDT nuevo
      // (textEnum: el valor nuevo no necesita migración).
      await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              name: 'Rappi CDT',
              type: AccountType.cdt,
              balance: const Value(2000000),
              interestRateEa: const Value(0.105),
            ),
          );
      final cdt = (await db.select(db.accounts).get()).firstWhere(
        (a) => a.name == 'Rappi CDT',
      );
      expect(cdt.type, AccountType.cdt);
      expect(cdt.interestRateEa, closeTo(0.105, 1e-9));

      await db.close();
    } finally {
      dir.deleteSync(recursive: true);
    }
  });
}
