import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/diagnostics/diagnostic_log.dart';

void main() {
  late Directory dir;
  late DateTime now;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('guaca_diag_test');
    now = DateTime(2026, 7, 3, 10, 0, 0);
  });

  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  DiagnosticLog makeLog({
    int maxBytes = 64 * 1024,
    int maxEntriesPerSession = 40,
    Future<String> Function()? versionLoader,
  }) {
    return DiagnosticLog(
      () async => dir,
      versionLoader: versionLoader ?? () async => '1.0.0+1',
      maxBytes: maxBytes,
      maxEntriesPerSession: maxEntriesPerSession,
      clock: () => now,
    );
  }

  final stack = StackTrace.fromString(
    '#0      main (package:guaca/main.dart:1234:5)\n'
    '#1      _boot (package:guaca/main.dart:56:7)',
  );

  test(
    'registra encabezado con versión, origen, tipo, mensaje y stack',
    () async {
      final log = makeLog();
      await log.record(StateError('algo se dañó'), stack, source: 'flutter');

      final content = await log.read();
      expect(content, contains('Informe de diagnóstico de Guaca'));
      expect(content, contains('versión 1.0.0+1'));
      expect(content, contains('2026-07-03T10:00:00'));
      expect(content, contains('· flutter ──'));
      expect(content, contains('StateError'));
      expect(content, contains('algo se dañó'));
      expect(content, contains('package:guaca/main.dart:1234:5'));
      expect(await log.entryCount(), 1);
    },
  );

  test('tacha las cifras del mensaje pero conserva el stack intacto', () async {
    final log = makeLog();
    await log.record(
      StateError('el saldo 1500000 no cuadra con 1.500.000 ni con 25,000'),
      stack,
      source: 'flutter',
    );

    final content = await log.read();
    expect(content, isNot(contains('1500000')));
    expect(content, isNot(contains('1.500.000')));
    expect(content, isNot(contains('25,000')));
    expect(content, contains('el saldo #### no cuadra con #### ni con ####'));
    // El stack NO se tacha: sus números son líneas de código.
    expect(content, contains('main.dart:1234:5'));
  });

  test('el mismo error en ráfaga se escribe una sola vez', () async {
    final log = makeLog();
    await log.record(StateError('bucle'), stack, source: 'flutter');
    now = now.add(const Duration(seconds: 1));
    await log.record(StateError('bucle'), stack, source: 'flutter');
    now = now.add(const Duration(seconds: 1));
    await log.record(StateError('bucle'), stack, source: 'flutter');
    expect(await log.entryCount(), 1);

    // Un error DISTINTO sí entra de una.
    await log.record(ArgumentError('otro'), stack, source: 'flutter');
    expect(await log.entryCount(), 2);
  });

  test(
    'el mismo error pasada la ventana de silencio vuelve a entrar',
    () async {
      final log = makeLog();
      await log.record(StateError('bucle'), stack, source: 'flutter');
      now = now.add(DiagnosticLog.burstWindow + const Duration(seconds: 1));
      await log.record(StateError('bucle'), stack, source: 'flutter');
      expect(await log.entryCount(), 2);
    },
  );

  test('tope por sesión: deja UNA nota y deja de escribir', () async {
    final log = makeLog(maxEntriesPerSession: 3);
    for (var i = 0; i < 6; i++) {
      await log.record(StateError('causa n$i'), stack, source: 'flutter');
    }
    final content = await log.read();
    expect(await log.entryCount(), 3);
    expect(RegExp('tope de errores').allMatches(content).length, 1);
  });

  test('rotación: el archivo queda acotado y conserva lo reciente', () async {
    final log = makeLog(maxBytes: 2048);
    for (var i = 0; i < 30; i++) {
      await log.record(StateError('causa n$i'), stack, source: 'flutter');
    }
    final content = await log.read();
    expect(content, isNot(contains('causa n0 ')));
    expect(content, contains('causa n29'));
    expect(content, contains('Se recortaron errores antiguos'));
    // Sigue teniendo encabezado (se reescribe al rotar).
    expect(content, startsWith('Informe de diagnóstico de Guaca'));
    final file = File(
      '${dir.path}${Platform.pathSeparator}'
      '${DiagnosticLog.fileName}',
    );
    expect(file.lengthSync(), lessThanOrEqualTo(2048));
  });

  test('clear borra el informe y reinicia los contadores', () async {
    final log = makeLog(maxEntriesPerSession: 2);
    await log.record(StateError('a'), stack, source: 'flutter');
    await log.record(StateError('b'), stack, source: 'flutter');
    await log.clear();
    expect(await log.read(), '');
    expect(await log.entryCount(), 0);

    // Tras borrar se puede volver a registrar (el tope se reinició) y el
    // encabezado se reescribe.
    await log.record(StateError('c'), stack, source: 'flutter');
    final content = await log.read();
    expect(await log.entryCount(), 1);
    expect(content, startsWith('Informe de diagnóstico de Guaca'));
  });

  test('nunca lanza aunque el directorio falle', () async {
    final log = DiagnosticLog(
      () async => throw const FileSystemException('sin permiso'),
      clock: () => now,
    );
    await log.record(StateError('x'), stack, source: 'flutter');
    expect(await log.read(), '');
    expect(await log.entryCount(), 0);
    await log.clear();
  });

  test(
    'si la versión no se puede leer, el encabezado dice desconocida',
    () async {
      final log = makeLog(
        versionLoader: () async => throw StateError('plugin'),
      );
      await log.record(StateError('x'), stack, source: 'flutter');
      expect(await log.read(), contains('versión desconocida'));
    },
  );

  test('un error sin stack se registra sin reventar', () async {
    final log = makeLog();
    await log.record(StateError('sin stack'), null, source: 'zona raíz');
    final content = await log.read();
    expect(await log.entryCount(), 1);
    expect(content, contains('· zona raíz ──'));
  });
}
