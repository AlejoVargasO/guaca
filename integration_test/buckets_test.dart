import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/categories_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/dashboard/presentation/widgets/buckets_summary_card.dart';
import 'package:guaca/features/reports/presentation/widgets/buckets_card.dart';
import 'package:guaca/features/transactions/data/transaction_repository.dart';

import 'robot.dart';

/// BD de demo para los cubos 50/30/20: ingreso + gastos clasificados en
/// necesidades/gustos, uno sin clasificar y un traslado a ahorro. Fechas en el
/// mes EN CURSO (DateTime.now) para que la tarjeta del Inicio (mes en curso) salga
/// poblada sin importar el reloj del emulador.
Future<AppDatabase> _bucketsDemoDatabase() async {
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
  final ahorros = await db.into(db.accounts).insert(
        AccountsCompanion.insert(name: 'Ahorros', type: AccountType.ahorro),
      );

  final cats = await db.select(db.categories).get();
  int expense(String name) => cats
      .firstWhere((c) => c.kind == CategoryKind.expense && c.name == name)
      .id;
  final incomeCat = cats.firstWhere((c) => c.kind == CategoryKind.income).id;

  await repo.createTransaction(
      type: TransactionType.income,
      amount: 3000000,
      accountId: banco,
      categoryId: incomeCat,
      date: d(1),
      note: 'Salario');
  await repo.createTransaction(
      type: TransactionType.expense,
      amount: 900000,
      accountId: banco,
      categoryId: expense('Arriendo'), // necesidad
      date: d(3));
  await repo.createTransaction(
      type: TransactionType.expense,
      amount: 400000,
      accountId: banco,
      categoryId: expense('Mercado'), // necesidad
      date: d(5));
  await repo.createTransaction(
      type: TransactionType.expense,
      amount: 250000,
      accountId: banco,
      categoryId: expense('Restaurantes'), // gusto
      date: d(7));
  await repo.createTransaction(
      type: TransactionType.expense,
      amount: 60000,
      accountId: banco,
      categoryId: expense('Suscripciones'), // gusto
      date: d(9));
  await repo.createTransaction(
      type: TransactionType.expense,
      amount: 50000,
      accountId: banco,
      categoryId: expense('Otros'), // sin clasificar
      date: d(11));
  await repo.createTransfer(
      amount: 300000,
      fromAccountId: banco,
      toAccountId: ahorros, // ahorro
      date: d(13),
      note: 'Ahorro');

  return db;
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('cubos 50/30/20: capturas de la feature', (tester) async {
    await pumpGuaca(tester, db: await _bucketsDemoDatabase());

    // 1) Inicio: tarjeta-resumen "Tu 50/30/20".
    await tester.ensureVisible(find.byType(BucketsSummaryCard));
    await shoot(binding, tester, '01_inicio_cubos');

    // 2) Reportes: tarjeta de 3 barras vs. recomendado.
    await tester.tap(find.byIcon(Icons.bar_chart_outlined));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(BucketsCard));
    await shoot(binding, tester, '02_reportes_cubos');
    // pageBack() busca el tooltip "Back" (inglés); la app está en español, así
    // que tocamos el BackButton directamente (independiente del idioma).
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    // 3) Ajustes: fila "Modelo 50/30/20".
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Modelo 50/30/20'));
    await shoot(binding, tester, '03_ajustes_preset');

    // 4) Diálogo de preset 50/30/20 vs 70/20/10.
    await tester.tap(find.text('Modelo 50/30/20'));
    await tester.pumpAndSettle();
    await shoot(binding, tester, '04_dialogo_preset');
    await tester.tap(find.text('50/30/20')); // cierra sin cambiar
    await tester.pumpAndSettle();

    // 5) Form de categoría con el selector "Cubo 50/30/20".
    await tester.tap(find.text('Categorías'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Arriendo'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Cubo 50/30/20'));
    await shoot(binding, tester, '05_form_categoria_cubo');
  });
}
