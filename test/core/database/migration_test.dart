import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/credits_table.dart';

void main() {
  test('migración v3 → v4 crea la tabla budgets y conserva los datos',
      () async {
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
      await db.into(db.budgets).insert(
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

  test('migración v4 → v5 crea las tablas de deudas y conserva los datos',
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

      await db.into(db.credits).insert(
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
  });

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

      await db.into(db.userSettings).insert(
            UserSettingsCompanion.insert(key: 'income.monthly', value: '2500000'),
          );
      final settings = await db.select(db.userSettings).get();
      expect(settings.length, 1);
      expect(settings.first.value, '2500000');

      await db.close();
    } finally {
      dir.deleteSync(recursive: true);
    }
  });

  test('migración v6 → v7 agrega piso del mínimo y modalidad al crédito',
      () async {
    final dir = Directory.systemTemp.createTempSync('guaca_mig7_test');
    final file = File('${dir.path}/guaca.sqlite');

    try {
      var db = AppDatabase(NativeDatabase(file));
      await db.select(db.categories).get(); // fuerza onCreate/seed
      // "Rebajar" a v6: quitar las columnas que introdujo la v7 y fijar version.
      await db.customStatement('ALTER TABLE credits DROP COLUMN min_payment_floor');
      await db.customStatement('ALTER TABLE credits DROP COLUMN modality');
      await db.customStatement('PRAGMA user_version = 6');
      await db.close();

      // Reabrir: onUpgrade(6, 7) añade de nuevo las columnas.
      db = AppDatabase(NativeDatabase(file));
      await db.into(db.credits).insert(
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
  });
}
