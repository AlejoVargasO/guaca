import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:guaca/core/diagnostics/diagnostic_log.dart';
import 'package:guaca/core/diagnostics/diagnostic_providers.dart';

import 'robot.dart';

/// E2E del informe de diagnóstico (Ajustes → Ayuda): sin errores avisa que no
/// hay nada; con un error registrado abre el diálogo con el conteo y la promesa
/// de privacidad; "Borrar" limpia. NO se toca "Enviar" aquí: abre el share
/// sheet del sistema (fuera de Flutter) y colgaría el test — ese camino es el
/// mismo `_export` de CSV/JSON ya probado.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('informe de diagnóstico: vacío → con error → borrar',
      (tester) async {
    // Log del escenario en un directorio temporal propio (no el real de la
    // app, que podría traer errores de corridas anteriores).
    final dir = await Directory.systemTemp.createTemp('guaca_diag_e2e');
    final log = DiagnosticLog(() async => dir,
        versionLoader: () async => 'e2e');
    await pumpGuaca(tester,
        overrides: [diagnosticLogProvider.overrideWithValue(log)]);

    // Inicio → Ajustes (engranaje del AppBar) → bajar hasta Ayuda.
    await tester.tap(find.byIcon(Icons.settings_outlined));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
        find.text('Informe de diagnóstico'), 200);
    await tester.pumpAndSettle();

    // Sin errores: SnackBar tranquilizador, ningún diálogo.
    await tapText(tester, 'Informe de diagnóstico');
    expect(find.textContaining('No hay errores registrados'), findsOneWidget);
    await shoot(binding, tester, 'diag_01_sin_errores');
    await tester.pump(const Duration(seconds: 5)); // drena el SnackBar

    // Con un error registrado: el diálogo muestra el conteo y la promesa.
    await log.record(
        StateError('fallo de prueba e2e'), StackTrace.current,
        source: 'e2e');
    await tapText(tester, 'Informe de diagnóstico');
    expect(find.textContaining('1 error técnico'), findsOneWidget);
    expect(find.textContaining('nunca tus montos'), findsOneWidget);
    expect(find.text('Enviar'), findsOneWidget);
    await shoot(binding, tester, 'diag_02_dialogo');

    // Borrar: SnackBar de confirmación y el informe queda vacío.
    await tapText(tester, 'Borrar');
    expect(find.text('Informe borrado.'), findsOneWidget);
    expect(await log.read(), '');
    await shoot(binding, tester, 'diag_03_borrado');
    await tester.pump(const Duration(seconds: 5)); // drena el SnackBar

    await dir.delete(recursive: true);
  });
}
