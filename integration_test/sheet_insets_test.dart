import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'robot.dart';

/// Regresión del hallazgo del 1er tester con navegación de 3 BOTONES: con
/// edge-to-edge (targetSdk 35+) las hojas inferiores se dibujaban debajo de la
/// barra del sistema y "Archivar cuenta" quedaba intocable. Correr con la
/// navegación de 3 botones activa:
///   adb shell cmd overlay enable com.android.internal.systemui.navbar.threebutton
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('la hoja de cuenta deja TODOS sus botones sobre la barra del '
      'sistema', (tester) async {
    await pumpGuaca(tester);

    // El inset inferior del sistema (barra de 3 botones). Si es 0, el emulador
    // está en gestos y este test no prueba nada: fallar claro para correrlo
    // en el modo correcto.
    final view = tester.view;
    final navInset = view.padding.bottom / view.devicePixelRatio;
    expect(navInset, greaterThan(0),
        reason: 'Activa la navegación de 3 botones en el emulador '
            '(cmd overlay enable ...navbar.threebutton)');
    final screenH = view.physicalSize.height / view.devicePixelRatio;

    // Cuentas → editar una existente (el caso reportado).
    await goToTab(tester, 'Cuentas');
    await tapText(tester, 'Bancolombia');
    expect(find.text('Archivar cuenta'), findsOneWidget);
    await shoot(binding, tester, 'insets_01_archivar_visible');

    // LA verificación: el botón queda POR ENCIMA de la barra del sistema.
    final rect = tester.getRect(find.text('Archivar cuenta'));
    expect(rect.bottom, lessThanOrEqualTo(screenH - navInset + 0.1),
        reason: 'El botón quedó debajo de la barra de navegación '
            '(bottom ${rect.bottom} vs límite ${screenH - navInset})');
  });
}
