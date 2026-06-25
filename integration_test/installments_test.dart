import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:guaca/features/debts/presentation/widgets/credit_tile.dart';

import 'robot.dart';

/// Escenario de **compras a cuotas / MSI** (N36/N37 Etapa 3) sobre el emulador.
/// Usa la BD de demo (que trae una Nevera a 12 MSI sobre la Visa): comprueba que
/// la sección "Compras a cuotas" se muestra en la tarjeta y que registrar una
/// cuota avanza el progreso.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('compras a cuotas: la tarjeta muestra el plan y se registra una cuota',
      (tester) async {
    await pumpGuaca(tester); // demo: incluye la Nevera a cuotas

    // "Tu dinero" en Inicio ya resta el pendiente del plan (1.200.000).
    await shoot(binding, tester, '01_inicio_tu_dinero');

    // Deudas: la tarjeta con su sección "Compras a cuotas".
    await goToTab(tester, 'Deudas');
    await tester.ensureVisible(find.byType(CreditTile));
    await tester.pumpAndSettle();
    expect(find.text('Compras a cuotas'), findsOneWidget);
    expect(find.text('Nevera'), findsOneWidget);
    expect(find.textContaining('0/12 cuotas'), findsOneWidget);
    await shoot(binding, tester, '02_tarjeta_compras_a_cuotas');

    // Registrar una cuota: menú de la compra → "Registrar cuota" → "Registrar".
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle();
    await tapText(tester, 'Registrar cuota');
    await shoot(binding, tester, '03_dialogo_registrar_cuota');
    await tapText(tester, 'Registrar');

    // El progreso avanzó a 1/12 (la cuota bajó el banco y avanzó el plan).
    await tester.ensureVisible(find.byType(CreditTile));
    await tester.pumpAndSettle();
    expect(find.textContaining('1/12 cuotas'), findsOneWidget);
    await shoot(binding, tester, '04_cuota_registrada_1_de_12');
  });
}
