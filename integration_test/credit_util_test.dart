import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/features/debts/presentation/widgets/credit_tile.dart';

import 'robot.dart';

/// BD de demo para la salud de la tarjeta: una tarjeta-Credit con cupo y un saldo
/// que la deja en uso ALTO (65% del cupo), para ver la barra de utilización.
Future<AppDatabase> _creditDemoDatabase() async {
  final db = AppDatabase(NativeDatabase.memory());
  await db.into(db.userSettings).insertOnConflictUpdate(
        UserSettingsCompanion.insert(key: 'tutorial.completed', value: 'true'),
      );

  await db.into(db.accounts).insert(
        AccountsCompanion.insert(name: 'Efectivo', type: AccountType.efectivo),
      );
  await db.into(db.credits).insert(
        CreditsCompanion.insert(
          type: CreditType.creditCard,
          name: 'Visa Bancolombia',
          currentBalance: 1300000,
          tasaEa: 0.2879,
          institutionCode: const drift.Value('bancolombia'),
          creditLimit: const drift.Value(2000000), // 65% usado → uso alto
          cutDay: const drift.Value(15),
          paymentDueDay: const drift.Value(5),
          minPaymentType: const drift.Value(MinPaymentType.percentOfBalance),
          minPaymentValue: const drift.Value(0.05),
          minPaymentFloor: const drift.Value(50000),
          modality: const drift.Value(CreditModality.consumo),
        ),
      );

  return db;
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('salud de la tarjeta: barra de utilización del cupo',
      (tester) async {
    await pumpGuaca(tester, db: await _creditDemoDatabase());

    await goToTab(tester, 'Deudas');
    await tester.ensureVisible(find.byType(CreditTile));
    await shoot(binding, tester, '01_tarjeta_utilizacion');
  });
}
