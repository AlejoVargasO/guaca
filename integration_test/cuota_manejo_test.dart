import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/features/debts/presentation/widgets/credit_tile.dart';

import 'robot.dart';

/// BD con una tarjeta cuya cuota de manejo ya está **vencida** (próximo cobro =
/// hoy, día de corte = hoy): el barrido de boot cobra EXACTAMENTE una cuota
/// fechada hoy, sin importar el reloj del emulador. Deuda inicial 200.000 → 235.000.
Future<AppDatabase> feeCardDatabase() async {
  final db = AppDatabase(NativeDatabase.memory());
  await db.into(db.userSettings).insertOnConflictUpdate(
        UserSettingsCompanion.insert(key: 'tutorial.completed', value: 'true'),
      );
  await db.into(db.accounts).insert(AccountsCompanion.insert(
        name: 'Bancolombia',
        type: AccountType.cuentaBancaria,
      ));
  final now = DateTime.now();
  await db.into(db.credits).insert(CreditsCompanion.insert(
        type: CreditType.creditCard,
        name: 'Visa',
        currentBalance: 200000,
        tasaEa: 0.2879,
        creditLimit: const drift.Value(3000000),
        cutDay: drift.Value(now.day),
        paymentDueDay: drift.Value(now.day),
        cuotaManejo: const drift.Value(35000),
        cuotaManejoNextCharge:
            drift.Value(DateTime(now.year, now.month, now.day)),
      ));
  return db;
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  // El demo (cuota futura, sin auto-cobro): el tile muestra la cuota y las fechas.
  // Este test toma las capturas (convertFlutterSurfaceToImage es 1 vez por corrida).
  testWidgets('la tarjeta del demo muestra cuota de manejo y corte/límite',
      (tester) async {
    await pumpGuaca(tester);

    await goToTab(tester, 'Deudas');
    await tester.ensureVisible(find.byType(CreditTile));
    await tester.pumpAndSettle();

    // Slice 2: la línea de cuota de manejo.
    expect(find.textContaining('Cuota de manejo'), findsWidgets);
    // Slice 1: corte y límite (insumo del recordatorio).
    expect(find.textContaining('Corta el día 15'), findsOneWidget);
    await shoot(binding, tester, '01_tarjeta_cuota_y_fechas');
  });

  // El cableado de boot end-to-end: una cuota vencida se cobra sola al arrancar.
  // Sin capturas (la superficie ya se convirtió en el test anterior); el valor
  // aquí es verificar el wiring, que los unitarios no cubren.
  testWidgets('la app cobra sola la cuota de manejo vencida al arrancar',
      (tester) async {
    await pumpGuaca(tester, db: await feeCardDatabase());
    // El barrido de boot (postFrameCallback de GuacaApp) postea el cargo de forma
    // asíncrona; le damos tiempo a completar y a que los streams refresquen.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    // Movimientos: aparece el cargo "Cuota de manejo".
    await goToTab(tester, 'Movimientos');
    await tester.pumpAndSettle();
    expect(find.textContaining('Cuota de manejo'), findsWidgets);

    // Deudas: la deuda rotativa subió 200.000 → 235.000.
    await goToTab(tester, 'Deudas');
    await tester.ensureVisible(find.byType(CreditTile));
    await tester.pumpAndSettle();
    expect(find.textContaining('235.000'), findsWidgets);
  });
}
