import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'robot.dart';

/// Escenario demo del **driver de depuración**: recorre GUACA con datos sembrados
/// y deja capturas en `build/screenshots/`. Sirve de plantilla: copia este
/// archivo, cambia los pasos y vuelve a correr `flutter drive` (ver la skill
/// `drive-guaca`). No reemplaza a los tests unitarios; es para VER la app.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('demo: transferencias de extremo a extremo', (tester) async {
    await pumpGuaca(tester);

    // Inicio: saldo total y flujo del mes (las transferencias no inflan el flujo).
    await shoot(binding, tester, '01_inicio');

    // Movimientos: las transferencias se ven como filas neutras "Origen → Destino".
    await goToTab(tester, 'Movimientos');
    await shoot(binding, tester, '02_movimientos');

    // Abrir la hoja de captura y pasar al 3er segmento "Transfer.".
    await tapText(tester, 'Movimiento'); // FAB extendido
    await tapText(tester, 'Transfer.'); // segmento de transferencia
    await shoot(binding, tester, '03_hoja_transferencia');
  });
}
