import 'package:drift/drift.dart' as drift;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/features/dashboard/presentation/widgets/goals_summary_card.dart';
import 'package:guaca/features/goals/presentation/goals_screen.dart';

import 'robot.dart';

/// BD de demo para las metas de ahorro: una cuenta de ahorro con saldo + dos
/// metas (una ligada con avance, otra sin cuenta) para poblar las vistas.
Future<AppDatabase> _goalsDemoDatabase() async {
  final db = AppDatabase(NativeDatabase.memory());
  await db.into(db.userSettings).insertOnConflictUpdate(
        UserSettingsCompanion.insert(key: 'tutorial.completed', value: 'true'),
      );
  final now = DateTime.now();

  final ahorroViaje = await db.into(db.accounts).insert(
        AccountsCompanion.insert(
          name: 'Ahorros Viaje',
          type: AccountType.ahorro,
          balance: const drift.Value(1500000),
        ),
      );
  await db.into(db.goals).insert(
        GoalsCompanion.insert(
          name: 'Viaje a San Andrés',
          targetAmount: 6000000,
          deadline: drift.Value(DateTime(now.year, now.month + 6, 15)),
          accountId: drift.Value(ahorroViaje),
        ),
      );
  await db.into(db.goals).insert(
        GoalsCompanion.insert(name: 'Computador', targetAmount: 3000000),
      );

  return db;
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('metas de ahorro: capturas de la feature', (tester) async {
    await pumpGuaca(tester, db: await _goalsDemoDatabase());

    // 1) Inicio: tarjeta-resumen de metas (conteo + la más pendiente).
    await tester.ensureVisible(find.byType(GoalsSummaryCard));
    await shoot(binding, tester, '01_inicio_metas');

    // 2) Pantalla de metas (lista con avance y aporte sugerido).
    await tester.tap(find.descendant(
      of: find.byType(GoalsSummaryCard),
      matching: find.text('Ver'),
    ));
    await tester.pumpAndSettle();
    await shoot(binding, tester, '02_pantalla_metas');

    // 3) Form de edición de una meta (nombre, monto, fecha, cuenta, borrar).
    await tester.tap(find.descendant(
      of: find.byType(GoalsScreen),
      matching: find.text('Viaje a San Andrés'),
    ));
    await tester.pumpAndSettle();
    await shoot(binding, tester, '03_form_meta');
  });
}
