import 'dart:io';

import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// Override (el tipo de los overrides de ProviderScope) vive en misc.dart en
// Riverpod 3; el paquete principal no lo re-exporta.
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/database_provider.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/categories_table.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/debts/domain/card_fee.dart';
import 'package:guaca/features/reports/data/net_worth_repository.dart';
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

/// Construye una BD en memoria con datos de demo: 2 cuentas (banco y efectivo) y
/// una **tarjeta de crédito** que vive como `Credit` (deuda con cupo, N36/N37);
/// un salario, un gasto desde el banco, un retiro de cajero (transferencia), un
/// **gasto con la tarjeta** (sube la deuda) y un **pago de la tarjeta** desde el
/// banco (baja banco y deuda). El tour de bienvenida queda marcado como visto para
/// que no interrumpa las capturas.
Future<AppDatabase> seededDemoDatabase() async {
  final db = AppDatabase(NativeDatabase.memory());

  // No mostrar el tour al arrancar (taparía la UI en las capturas).
  await db.into(db.userSettings).insertOnConflictUpdate(
        UserSettingsCompanion.insert(
            key: 'tutorial.completed', value: 'true'),
      );

  final repo = TransactionRepository(db);
  final now = DateTime.now();

  final banco = await db.into(db.accounts).insert(AccountsCompanion.insert(
        name: 'Bancolombia',
        type: AccountType.cuentaBancaria,
        institutionCode: const drift.Value('bancolombia'),
      ));
  final efectivo = await db.into(db.accounts).insert(
        AccountsCompanion.insert(name: 'Efectivo', type: AccountType.efectivo),
      );
  // La tarjeta vive como Credit (deuda con cupo), no como cuenta (N36/N37).
  final visa = await db.into(db.credits).insert(CreditsCompanion.insert(
        type: CreditType.creditCard,
        name: 'Visa',
        institutionCode: const drift.Value('bancolombia'),
        currentBalance: 800000, // deuda inicial
        tasaEa: 0.2879,
        creditLimit: const drift.Value(3000000),
        cutDay: const drift.Value(15),
        paymentDueDay: const drift.Value(5),
        // Cuota de manejo con próximo cobro a futuro (el próximo día de corte, como
        // lo calcularía la app): muestra la línea en el tile y suma al DTI, sin
        // auto-cobrar durante las capturas (estable).
        cuotaManejo: const drift.Value(35000),
        cuotaManejoNextCharge:
            drift.Value(firstCuotaManejoCharge(now, cuotaManejoChargeDay(15))),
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
  // Un gasto CON la tarjeta: sube su deuda y cuenta como gasto con categoría.
  await repo.createTransaction(
      type: TransactionType.expense,
      amount: 150000,
      creditId: visa,
      categoryId: foodCat,
      date: DateTime(2026, 6, 7),
      note: 'Compra con Visa');
  // El pago de la tarjeta desde el banco: baja el banco y la deuda (no infla el flujo).
  await repo.createTransfer(
      amount: 300000,
      fromAccountId: banco,
      toCreditId: visa,
      date: DateTime(2026, 6, 8),
      note: 'Pago Visa');
  // Una "suscripción zombie" para la tarjeta de Reportes (Oleada 2, slice 5):
  // Netflix cobrado los últimos 3 meses (relativo a hoy para caer siempre en
  // la ventana de detección), mismo monto → sospechoso "¿todavía la usas?".
  for (var i = 2; i >= 0; i--) {
    await repo.createTransaction(
        type: TransactionType.expense,
        amount: 30000,
        accountId: banco,
        categoryId: foodCat,
        recipientName: 'Netflix',
        date: DateTime(now.year, now.month - i, 1));
  }
  // Una **compra a cuotas** (MSI) sobre la Visa (N36/N37 Etapa 3): resta del cupo y
  // de "Tu dinero" por su pendiente, aparte del saldo rotativo. Cuota $100.000 × 12.
  await db.into(db.installmentPurchases).insert(InstallmentPurchasesCompanion.insert(
        creditId: visa,
        description: 'Nevera',
        categoryId: drift.Value(foodCat),
        principal: 1200000,
        installments: 12,
        purchaseDate: DateTime(2026, 6, 6),
      ));
  // Patrimonio de meses pasados (N36/N37 Etapa 4): una tendencia de recuperación
  // (de deuda a positivo) para que el gráfico de Reportes no nazca vacío en el demo.
  // El mes EN CURSO lo graba la app sola (HomeShell). Relativo a hoy para que caiga
  // siempre dentro de la ventana del gráfico, sea cual sea el reloj del emulador.
  const pastValues = [-300000, -100000, 0, 100000, 180000]; // M-5 … M-1
  for (var i = 0; i < pastValues.length; i++) {
    // Misma clave de mes (mediodía UTC) que usa la app al grabar.
    final m = NetWorthRepository.monthKey(
        DateTime(now.year, now.month - (pastValues.length - i)));
    await db.into(db.netWorthSnapshots).insert(NetWorthSnapshotsCompanion.insert(
          month: m,
          netWorth: pastValues[i],
          capturedAt: drift.Value(m),
        ));
  }

  return db;
}

/// Lanza la app real (GuacaApp) con la BD [db] inyectada (por defecto, la de
/// demo) y espera a que asiente. No usa `main()` para no arrastrar el zone de
/// errores ni el pedido de permiso de notificaciones. [overrides] permite
/// inyectar otros providers del escenario (p. ej. el informe de diagnóstico).
Future<void> pumpGuaca(WidgetTester tester,
    {AppDatabase? db, List<Override> overrides = const []}) async {
  final database = db ?? await seededDemoDatabase();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [databaseProvider.overrideWithValue(database), ...overrides],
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
