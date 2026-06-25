import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:guaca/features/reports/presentation/widgets/net_worth_card.dart';

import 'robot.dart';

/// Escenario de **patrimonio neto en el tiempo** (N36/N37 Etapa 4) sobre el
/// emulador. La BD de demo trae varios meses de patrimonio (tendencia de
/// recuperación); el mes en curso lo graba la app sola al cargar. Comprueba que la
/// tarjeta de tendencia aparece en Reportes.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Reportes muestra la tarjeta de patrimonio en el tiempo',
      (tester) async {
    await pumpGuaca(tester); // demo con snapshots de patrimonio

    await shoot(binding, tester, '01_inicio');

    // Abre Reportes desde el botón del AppBar de Inicio.
    await tester.tap(find.byTooltip('Reportes'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byType(NetWorthCard));
    await tester.pumpAndSettle();
    expect(find.text('Tu patrimonio en el tiempo'), findsOneWidget);
    // Hay tendencia (≥ 2 puntos): aparece el delta del mes, no el estado vacío.
    expect(find.textContaining('este mes'), findsWidgets);
    expect(find.textContaining('se irá dibujando'), findsNothing);
    await shoot(binding, tester, '02_patrimonio_en_el_tiempo');
  });
}
