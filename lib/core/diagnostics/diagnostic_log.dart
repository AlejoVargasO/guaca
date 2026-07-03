import 'dart:async';
import 'dart:io';

/// Registro LOCAL de errores técnicos: el "informe de diagnóstico".
///
/// Guaca no recolecta datos, y este archivo no cambia eso: vive en el
/// almacenamiento privado de la app y SOLO sale del teléfono cuando el usuario
/// toca "Enviar" en Ajustes → Ayuda (el mismo principio del respaldo JSON).
/// Complementa a Android vitals: los errores de Dart que NO tumban el proceso
/// (una pantalla que falla al construirse, un provider que revienta) nunca
/// llegan a vitals, y sin esto no dejarían rastro alguno.
///
/// Qué guarda cada entrada: fecha, origen, tipo de error, mensaje y stack
/// trace. Qué NO guarda: montos, cuentas, categorías ni nada del usuario — y
/// por si una excepción trae cifras en el mensaje (un saldo en un "Bad
/// state"), se tachan antes de escribir. El stack se conserva intacto: sus
/// números son líneas de código, no datos.
class DiagnosticLog {
  DiagnosticLog(
    this._directoryLoader, {
    this.versionLoader,
    this.maxBytes = 64 * 1024,
    this.maxEntriesPerSession = 40,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  static const fileName = 'guaca-diagnostico.txt';

  /// Ventana en la que un error idéntico repetido NO se vuelve a escribir
  /// (un build que falla en cada frame dispararía decenas por segundo).
  static const burstWindow = Duration(seconds: 10);

  final Future<Directory> Function() _directoryLoader;

  /// Versión de la app para el encabezado (package_info); lazy porque en
  /// `main()` el binding aún no está listo cuando se construye el log.
  final Future<String> Function()? versionLoader;

  /// Tamaño máximo del archivo; al superarlo se recortan las entradas viejas.
  final int maxBytes;

  /// Tope de entradas por sesión: pasado el tope se deja UNA nota y se calla.
  final int maxEntriesPerSession;

  final DateTime Function() _clock;

  /// Cola que serializa todo acceso al archivo (los hooks de error pueden
  /// disparar en ráfaga desde varios puntos a la vez).
  Future<void> _queue = Future<void>.value();

  String? _lastSignature;
  DateTime? _lastAt;
  int _sessionEntries = 0;
  bool _capNoted = false;
  String? _version;

  /// Registra un error. NUNCA lanza: el diagnóstico es accesorio y un fallo
  /// aquí (sin espacio, sin permiso) solo pierde la entrada.
  Future<void> record(
    Object error,
    StackTrace? stack, {
    required String source,
  }) {
    final at = _clock();
    return _enqueue(() => _write(error, stack, source: source, at: at));
  }

  /// Contenido completo del informe ('' si aún no hay nada o no se pudo leer).
  Future<String> read() {
    final result = _queue
        .then((_) async {
          final file = await _file();
          if (!await file.exists()) return '';
          return file.readAsString();
        })
        .catchError((_) => '');
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  /// Cuántos errores hay registrados (para el diálogo de Ajustes).
  Future<int> entryCount() async {
    final content = await read();
    return RegExp(r'^── ', multiLine: true).allMatches(content).length;
  }

  /// Borra el informe (decisión del usuario en Ajustes).
  Future<void> clear() => _enqueue(() async {
    final file = await _file();
    if (await file.exists()) await file.delete();
    _lastSignature = null;
    _lastAt = null;
    _sessionEntries = 0;
    _capNoted = false;
  });

  /// Encadena [action] en la cola y traga cualquier error de I/O.
  Future<void> _enqueue(Future<void> Function() action) {
    final result = _queue.then((_) => action()).catchError((_) {});
    _queue = result;
    return result;
  }

  Future<File> _file() async {
    final dir = await _directoryLoader();
    return File('${dir.path}${Platform.pathSeparator}$fileName');
  }

  Future<void> _write(
    Object error,
    StackTrace? stack, {
    required String source,
    required DateTime at,
  }) async {
    if (_sessionEntries >= maxEntriesPerSession) {
      if (_capNoted) return;
      _capNoted = true;
      final file = await _file();
      await file.writeAsString(
        '(Se alcanzó el tope de errores de esta sesión; '
        'los siguientes no se registran.)\n',
        mode: FileMode.append,
        flush: true,
      );
      return;
    }

    final message = _redact(_truncate(error.toString(), 500));
    final signature = '$source|${error.runtimeType}|${_truncate(message, 120)}';
    if (signature == _lastSignature &&
        _lastAt != null &&
        at.difference(_lastAt!) < burstWindow) {
      return; // el mismo error en ráfaga: con una entrada basta
    }
    _lastSignature = signature;
    _lastAt = at;
    _sessionEntries++;

    final entry = StringBuffer()
      ..writeln('── ${at.toIso8601String()} · $source ──')
      ..writeln('${error.runtimeType} · $message');
    if (stack != null) {
      final lines = stack.toString().trimRight().split('\n');
      entry.writeln(lines.take(30).join('\n'));
      if (lines.length > 30) entry.writeln('(… stack recortado)');
    }
    entry.writeln();

    final file = await _file();
    final exists = await file.exists();
    final length = exists ? await file.length() : 0;

    if (!exists || length == 0) {
      await file.writeAsString(await _header(), flush: true);
    } else if (length + entry.length > maxBytes) {
      await _rotate(file);
    }
    await file.writeAsString(
      entry.toString(),
      mode: FileMode.append,
      flush: true,
    );
  }

  /// Conserva solo la mitad más reciente del archivo (cortando en el borde de
  /// una entrada) para que nunca crezca sin límite.
  Future<void> _rotate(File file) async {
    final content = await file.readAsString();
    final cutFrom = content.length - (maxBytes ~/ 2);
    var cut = content.indexOf('\n── ', cutFrom < 0 ? 0 : cutFrom);
    if (cut < 0) cut = content.length; // una sola entrada gigante: bórrala
    await file.writeAsString(
      '${await _header()}(Se recortaron errores antiguos.)\n\n'
      '${content.substring(cut).trimLeft()}',
      flush: true,
    );
  }

  Future<String> _header() async {
    if (_version == null) {
      try {
        _version = await versionLoader?.call() ?? 'desconocida';
      } catch (_) {
        _version = 'desconocida';
      }
    }
    return 'Informe de diagnóstico de Guaca (versión $_version)\n'
        'Solo errores técnicos: tipo, mensaje (cifras tachadas) y stack.\n'
        'No contiene montos, cuentas, movimientos ni datos personales.\n\n';
  }

  /// Tacha cifras del MENSAJE: números largos (1500000) y números agrupados
  /// con puntos o comas (1.500.000 / 25,000). El stack no pasa por aquí — sus
  /// números son líneas de código y valen oro para depurar.
  static String _redact(String message) => message.replaceAll(
    RegExp(r'\d{1,3}(?:[.,]\d{3})+(?:[.,]\d+)?|\d{4,}'),
    '####',
  );

  static String _truncate(String s, int max) =>
      s.length <= max ? s : '${s.substring(0, max)}…';
}
