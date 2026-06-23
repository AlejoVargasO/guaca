import 'dart:io';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/database_provider.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/categories_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/transactions/data/transaction_repository.dart';
import 'package:guaca/main.dart' show GuacaApp;

/// Harness compartido para conducir GUACA de forma **determinista** sobre el
/// emulador/dispositivo (driver de depuración). En vez de adivinar coordenadas
/// con `adb input tap`, aquí se interactúa por elemento (texto/llave) y se piden
/// capturas con nombre. Lo usan los escenarios de `integration_test/`.
///
/// Idea central: se inyecta una **base de datos en memoria sembrada** vía
/// `databaseProvider.overrideWithValue(...)`, así cada corrida arranca con un
/// estado conocido (mismas cuentas, mismos movimientos) sin tocar la BD real del
/// dispositivo. Para tu propio escenario, pásale una BD distinta a [pumpGuaca].

/// Construye una BD en memoria con datos de demo: 3 cuentas (banco, efectivo y
/// una tarjeta con deuda), un salario, un gasto y **dos transferencias** (un
/// retiro de cajero y el pago de la tarjeta). El tour de bienvenida queda marcado
/// como visto para que no interrumpa las capturas.
Future<AppDatabase> seededDemoDatabase() async {
  final db = AppDatabase(NativeDatabase.memory());

  // No mostrar el tour al arrancar (taparía la UI en las capturas).
  await db.into(db.userSettings).insertOnConflictUpdate(
        UserSettingsCompanion.insert(
            key: 'tutorial.completed', value: 'true'),
      );

  final repo = TransactionRepository(db);

  final banco = await db.into(db.accounts).insert(AccountsCompanion.insert(
        name: 'Bancolombia',
        type: AccountType.cuentaBancaria,
        institutionCode: const drift.Value('bancolombia'),
      ));
  final efectivo = await db.into(db.accounts).insert(
        AccountsCompanion.insert(name: 'Efectivo', type: AccountType.efectivo),
      );
  final visa = await db.into(db.accounts).insert(AccountsCompanion.insert(
        name: 'Visa',
        type: AccountType.tarjetaCredito,
        institutionCode: const drift.Value('bancolombia'),
        balance: const drift.Value(800000), // deuda inicial
      ));

  final cats = await db.select(db.categories).get();
  final incomeCat = cats.firstWhere((c) => c.kind == CategoryKind.income).id;
  final foodCat = cats
      .firstWhere((c) => c.name.toLowerCase().contains('restaurante'),
          orElse: () => cats.firstWhere((c) => c.kind == CategoryKind.expense))
      .id;

  await repo.createTransaction(
      type: TransactionType.income,
      amount: 2500000,
      accountId: banco,
      categoryId: incomeCat,
      date: DateTime(2026, 6, 1),
      note: 'Salario');
  await repo.createTransaction(
      type: TransactionType.expense,
      amount: 120000,
      accountId: banco,
      categoryId: foodCat,
      date: DateTime(2026, 6, 3));
  await repo.createTransfer(
      amount: 200000,
      fromAccountId: banco,
      toAccountId: efectivo,
      date: DateTime(2026, 6, 5),
      note: 'Retiro cajero');
  await repo.createTransfer(
      amount: 300000,
      fromAccountId: banco,
      toAccountId: visa,
      date: DateTime(2026, 6, 8),
      note: 'Pago Visa');

  return db;
}

/// Lanza la app real (GuacaApp) con la BD [db] inyectada (por defecto, la de
/// demo) y espera a que asiente. No usa `main()` para no arrastrar el zone de
/// errores ni el pedido de permiso de notificaciones.
Future<void> pumpGuaca(WidgetTester tester, {AppDatabase? db}) async {
  final database = db ?? await seededDemoDatabase();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [databaseProvider.overrideWithValue(database)],
      child: const GuacaApp(),
    ),
  );
  await tester.pumpAndSettle();
}

bool _surfaceConverted = false;

/// Toma una captura con [name] (queda en `build/screenshots/<name>.png`). En
/// Android hay que convertir la superficie a imagen UNA vez antes de la primera
/// captura; las siguientes reflejan el estado actual de la UI.
Future<void> shoot(
  IntegrationTestWidgetsFlutterBinding binding,
  WidgetTester tester,
  String name,
) async {
  await tester.pumpAndSettle();
  if (Platform.isAndroid && !_surfaceConverted) {
    await binding.convertFlutterSurfaceToImage();
    _surfaceConverted = true;
  }
  await tester.pumpAndSettle();
  await binding.takeScreenshot(name);
}

/// Cambia de pestaña tocando su etiqueta en la barra inferior (Inicio,
/// Movimientos, Deudas, Presupuesto, Cuentas).
Future<void> goToTab(WidgetTester tester, String label) async {
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
}

/// Toca el primer widget cuyo texto sea exactamente [text] y espera a que asiente.
Future<void> tapText(WidgetTester tester, String text) async {
  await tester.tap(find.text(text).first);
  await tester.pumpAndSettle();
}
