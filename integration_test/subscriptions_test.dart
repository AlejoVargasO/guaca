import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'robot.dart';

/// Escenario de **posibles suscripciones** (Oleada 2, slice 5) sobre el
/// emulador. La BD de demo trae un "Netflix" cobrado 3 meses seguidos: la
/// tarjeta calmada aparece en Reportes y "Ya la revisé" la descarta en vivo.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Reportes sugiere la suscripción y "Ya la revisé" la descarta',
      (tester) async {
    await pumpGuaca(tester); // demo: incluye Netflix 3 meses seguidos

    // Abre Reportes desde el botón del AppBar de Inicio.
    await tester.tap(find.byTooltip('Reportes'));
    await tester.pumpAndSettle();

    // La tarjeta de posibles suscripciones, con Netflix y su monto típico.
    // (scrollUntilVisible: el ListView de Reportes construye perezoso y la
    // tarjeta vive debajo de tres tarjetas altas — ensureVisible no la ve.)
    await tester.scrollUntilVisible(
      find.text('Posibles suscripciones'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('Netflix'), findsOneWidget);
    expect(find.textContaining('/mes · lleva 3 meses'), findsOneWidget);
    await shoot(binding, tester, '01_posibles_suscripciones');

    // Descartar: la fila (y la tarjeta, al ser la única) desaparece en vivo.
    await tapText(tester, 'Ya la revisé');
    expect(find.text('Posibles suscripciones'), findsNothing);
    expect(find.text('Netflix'), findsNothing);
    await shoot(binding, tester, '02_descartada');
  });
}
