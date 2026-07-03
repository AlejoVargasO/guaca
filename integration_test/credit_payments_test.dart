import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:guaca/features/debts/presentation/widgets/credit_tile.dart';

import 'robot.dart';

/// Escenario de **"Ver pagos"** (Oleada 2, slice 4) sobre el emulador. Usa la BD
/// de demo (que trae un "Pago Visa" de $300.000 desde Bancolombia, con saldo
/// previo de $950.000): comprueba que la pantalla muestra los totales del año y
/// el desglose capital/interés del pago.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Ver pagos: historial del pago de la Visa con su desglose',
      (tester) async {
    await pumpGuaca(tester); // demo: incluye el pago de la Visa

    // Deudas → tocar la tarjeta abre su hoja de acciones.
    await goToTab(tester, 'Deudas');
    await tester.ensureVisible(find.byType(CreditTile));
    await tester.pumpAndSettle();
    await tapText(tester, 'Visa');
    expect(find.text('Ver pagos'), findsOneWidget);
    await shoot(binding, tester, '01_acciones_credito_ver_pagos');

    // "Ver pagos": totales del año + el pago con su desglose y su origen.
    await tapText(tester, 'Ver pagos');
    expect(find.text('Pagos de Visa'), findsOneWidget);
    expect(find.text('En ${DateTime.now().year}'), findsOneWidget);
    expect(find.text('A capital'), findsOneWidget);
    expect(find.text('A intereses'), findsOneWidget);
    // La línea del desglose del pago ("Capital $X · Interés $Y"). El separador
    // '· Interés' distingue el tile de la nota "Interés estimado sobre…".
    expect(find.textContaining('Capital '), findsOneWidget);
    expect(find.textContaining('· Interés '), findsOneWidget);
    expect(find.textContaining('desde Bancolombia'), findsOneWidget);
    await shoot(binding, tester, '02_ver_pagos_desglose');
  });
}
