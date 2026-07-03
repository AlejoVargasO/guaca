import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'robot.dart';

/// Humo E2E tras la auditoría adversarial final: la app arranca con demo,
/// el Inicio y Cuentas renderizan (con el header nuevo "Total en cuentas",
/// M16), se registra un gasto de un toque y "Pagos fijos" abre. Deja capturas
/// en `build/screenshots/`.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('humo post-auditoría: Inicio, Cuentas, gasto y Pagos fijos',
      (tester) async {
    await pumpGuaca(tester);

    // Inicio: el número héroe está.
    expect(find.text('Tu dinero'), findsWidgets);
    await shoot(binding, tester, '01_auditoria_inicio');

    // Cuentas: el header nuevo suma LO LISTADO (auditoría final M16).
    // Banco: 2.500.000 − 120.000 − 200.000 − 300.000 − 3×30.000 = 1.790.000
    // Efectivo: +200.000 → Total en cuentas = 1.990.000.
    await goToTab(tester, 'Cuentas');
    expect(find.text('Total en cuentas'), findsOneWidget);
    expect(find.text(r'$1.990.000'), findsOneWidget);
    await shoot(binding, tester, '02_auditoria_cuentas');

    // Registrar un gasto nuevo desde el FAB del Inicio.
    await goToTab(tester, 'Inicio');
    await tapText(tester, 'Movimiento'); // FAB extendido
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Monto'), '45000');
    await tester.pumpAndSettle();
    // El teclado puede tapar el botón dentro del bottom sheet: scroll primero.
    await tester.ensureVisible(find.text('Guardar movimiento'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Guardar movimiento');
    // El gasto quedó: el flujo del mes lo refleja y no hubo error.
    expect(find.text('No se pudo guardar el movimiento. Inténtalo de nuevo.'),
        findsNothing);

    // Pagos fijos abre (pantalla push sobre el Inicio) desde su tarjeta.
    // scrollUntilVisible, no ensureVisible: lección E2E de CONCERNS (las
    // tarjetas bajo el fold pueden no estar construidas aún).
    final pagosFijos = find.text('Pagos fijos');
    await tester.scrollUntilVisible(pagosFijos, 300,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(
      of: find.ancestor(of: pagosFijos, matching: find.byType(Card)),
      matching: find.text('Crear'),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Aún no tienes pagos fijos'), findsOneWidget);
    await shoot(binding, tester, '03_auditoria_pagos_fijos');
  });
}
