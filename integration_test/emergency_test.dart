import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/categories_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/emergency/presentation/widgets/emergency_fund_card.dart';
import 'package:guaca/features/transactions/data/transaction_repository.dart';

import 'robot.dart';

/// BD de demo para el fondo de emergencia: gastos esenciales (necesidad) en el
/// mes en curso + una cuenta de ahorro con saldo, para que la meta autocalculada
/// y el progreso salgan poblados.
Future<AppDatabase> _emergencyDemoDatabase() async {
  final db = AppDatabase(NativeDatabase.memory());
  await db.into(db.userSettings).insertOnConflictUpdate(
        UserSettingsCompanion.insert(key: 'tutorial.completed', value: 'true'),
      );
  final repo = TransactionRepository(db);
  final now = DateTime.now();
  DateTime d(int day) => DateTime(now.year, now.month, day);

  final banco = await db.into(db.accounts).insert(
        AccountsCompanion.insert(
            name: 'Bancolombia', type: AccountType.cuentaBancaria),
      );
  // Cuenta de ahorro con saldo (de aquí sale "lo ahorrado" del fondo).
  await db.into(db.accounts).insert(AccountsCompanion.insert(
        name: 'Ahorros',
        type: AccountType.ahorro,
        balance: const drift.Value(2000000),
      ));

  final cats = await db.select(db.categories).get();
  int expense(String name) => cats
      .firstWhere((c) => c.kind == CategoryKind.expense && c.name == name)
      .id;

  // Gastos de necesidad del mes (base del fondo: 900k + 400k = 1.3M/mes).
  await repo.createTransaction(
      type: TransactionType.expense,
      amount: 900000,
      accountId: banco,
      categoryId: expense('Arriendo'),
      date: d(3));
  await repo.createTransaction(
      type: TransactionType.expense,
      amount: 400000,
      accountId: banco,
      categoryId: expense('Mercado'),
      date: d(5));

  return db;
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('fondo de emergencia: capturas de la feature', (tester) async {
    await pumpGuaca(tester, db: await _emergencyDemoDatabase());

    // 1) Inicio: tarjeta del fondo de emergencia (barra de progreso + faltante).
    await tester.ensureVisible(find.byType(EmergencyFundCard));
    await shoot(binding, tester, '01_inicio_fondo');

    // 2) Pantalla de detalle/config (meta, barra, meses, cuenta).
    await tester.tap(find.descendant(
      of: find.byType(EmergencyFundCard),
      matching: find.text('Ver'),
    ));
    await tester.pumpAndSettle();
    await shoot(binding, tester, '02_pantalla_fondo');
  });
}
