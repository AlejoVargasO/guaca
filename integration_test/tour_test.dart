import 'package:drift/drift.dart' as drift;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:guaca/core/database/app_database.dart';

import 'robot.dart';

/// E2E del tour de bienvenida COMPLETO: recorre todos los pasos verificando
/// que en CADA globo el botón (Siguiente / ¡Listo!) quede dentro de la
/// pantalla — regresión del bug del primer tester (el globo de "flujo del
/// mes" se desbordaba y el tour quedaba atascado). Correrlo también con la
/// pantalla recortada (`adb shell wm size 1080x1920`) para simular teléfonos
/// más cortos que el emulador.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('tour Completo: cada globo cabe y el botón siempre es visible',
      (tester) async {
    // Demo sembrado pero con el tour SIN ver, para que el diálogo aparezca.
    final db = await seededDemoDatabase();
    await (db.update(db.userSettings)
          ..where((t) => t.key.equals('tutorial.completed')))
        .write(const UserSettingsCompanion(value: drift.Value('false')));
    await pumpGuaca(tester, db: db);

    expect(find.text('¿Te muestro cómo funciona GUACA?'), findsOneWidget);
    await tapText(tester, 'Completo · todas las funciones');

    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    Finder button() {
      final done = find.text('¡Listo!');
      return done.evaluate().isNotEmpty ? done : find.text('Siguiente');
    }

    var steps = 0;
    var shotFlujo = false;
    var shotRecurrencias = false;
    for (var i = 0; i < 25; i++) {
      await tester.pumpAndSettle();
      var btn = button();
      if (btn.evaluate().isEmpty) {
        // Pequeña tregua: entre mini-tours hay scroll + animación de foco.
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        btn = button();
      }
      expect(btn.evaluate().isNotEmpty, isTrue,
          reason: 'sin globo visible en el paso ${i + 1}');
      steps++;

      // LA verificación del bug: el botón de avance dentro de la pantalla.
      final rect = tester.getRect(btn.first);
      expect(rect.top >= 0 && rect.bottom <= screen.height, isTrue,
          reason: 'el botón quedó fuera de pantalla en el paso ${i + 1} '
              '(rect: $rect, pantalla: ${screen.height})');

      if (!shotFlujo &&
          find.text('El flujo del mes').evaluate().isNotEmpty) {
        await shoot(binding, tester, 'tour_01_flujo_del_mes');
        shotFlujo = true;
      }
      if (!shotRecurrencias &&
          find.text('Pagos que se repiten').evaluate().isNotEmpty) {
        await shoot(binding, tester, 'tour_02_recurrencias_bajo_fold');
        shotRecurrencias = true;
      }

      final isDone = find.text('¡Listo!').evaluate().isNotEmpty;
      await tester.tap(btn.first);
      await tester.pump(const Duration(milliseconds: 300));
      if (isDone) break;
    }

    await tester.pumpAndSettle();
    expect(find.text('Siguiente'), findsNothing);
    // El Completo trae ~14 pasos con el demo sembrado; si un día se omiten
    // muchos en silencio, esto lo delata.
    expect(steps, greaterThanOrEqualTo(10));
    await shoot(binding, tester, 'tour_03_fin');
  });
}
