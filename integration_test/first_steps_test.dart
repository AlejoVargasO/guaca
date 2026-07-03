import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:guaca/core/database/app_database.dart';

import 'robot.dart';

/// E2E del onboarding guiado "Primeros pasos" (usuario NUEVO, BD vacía): la
/// tarjeta aparece en el Inicio, cada paso abre su formulario REAL, los checks
/// se marcan solos y nada se borra — lo creado ES la configuración del usuario.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  /// BD vacía de usuario nuevo (solo el tour marcado como visto, para que el
  /// diálogo de bienvenida no tape las capturas).
  Future<AppDatabase> emptyDb() async {
    final db = AppDatabase(NativeDatabase.memory());
    await db.into(db.userSettings).insertOnConflictUpdate(
          UserSettingsCompanion.insert(
              key: 'tutorial.completed', value: 'true'),
        );
    return db;
  }

  testWidgets('primeros pasos: cuenta y movimiento reales, checks en vivo',
      (tester) async {
    await pumpGuaca(tester, db: await emptyDb());

    // Usuario nuevo: la tarjeta está, con los 3 pasos pendientes.
    expect(find.text('Primeros pasos'), findsOneWidget);
    expect(find.byIcon(Icons.radio_button_unchecked), findsNWidgets(3));
    await shoot(binding, tester, '01_primeros_pasos');

    // Paso 1: crear la primera cuenta (formulario REAL de cuentas).
    await tapText(tester, 'Crea tu primera cuenta');
    expect(find.text('Nueva cuenta'), findsOneWidget);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Nombre'), 'Efectivo');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Guardar cuenta'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Guardar cuenta');

    // El check se marcó solo (dato real en la BD, nada que borrar).
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.byIcon(Icons.radio_button_unchecked), findsNWidgets(2));
    await shoot(binding, tester, '02_primer_check');

    // Paso 2: anotar el primer movimiento (hoja REAL de captura).
    await tapText(tester, 'Anota tu primer movimiento');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Monto'), '25000');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Guardar movimiento'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Guardar movimiento');

    expect(find.byIcon(Icons.check_circle), findsNWidgets(2));
    await shoot(binding, tester, '03_segundo_check');

    // Paso 3: lleva a la pestaña Presupuesto (ahí el FAB "Fijar límite").
    await tapText(tester, 'Ponle tope a una categoría');
    expect(find.text('Fijar límite'), findsOneWidget);
    await shoot(binding, tester, '04_presupuesto');
  });
}
