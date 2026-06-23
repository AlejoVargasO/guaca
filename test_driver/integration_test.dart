import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

/// Driver de `flutter drive` para los tests de `integration_test/`.
///
/// Su única tarea extra frente al driver por defecto es **guardar en el host**
/// cada captura que el test pida con `binding.takeScreenshot('nombre')`: los
/// bytes llegan aquí por el canal del driver y los escribimos como PNG en
/// `build/screenshots/`. Así las capturas quedan en el PC (no en el dispositivo)
/// y se pueden abrir/revisar al instante.
///
/// Correr:
///   flutter drive \
///     --driver=test_driver/integration_test.dart \
///     --target=integration_test/app_test.dart \
///     -d emulator-5554
Future<void> main() async {
  await integrationDriver(
    onScreenshot: (String name, List<int> bytes, [Map<String, Object?>? args]) async {
      final dir = Directory('build/screenshots');
      if (!dir.existsSync()) dir.createSync(recursive: true);
      File('${dir.path}/$name.png').writeAsBytesSync(bytes);
      return true;
    },
  );
}
