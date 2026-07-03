import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import 'diagnostic_log.dart';

/// Instancia única del informe de diagnóstico. `main()` la crea a mano (los
/// hooks de error se instalan antes de que exista el ProviderScope) y la
/// inyecta con un override; este cuerpo queda como respaldo para árboles que
/// no pasan por `main()` (p. ej. integration tests).
final diagnosticLogProvider = Provider<DiagnosticLog>((ref) {
  return DiagnosticLog(getApplicationSupportDirectory);
});

/// Un provider que falla deja al usuario frente al FriendlyErrorView, pero
/// para Android vitals la app "no crasheó": ese fallo solo deja rastro si
/// este observer lo manda al informe de diagnóstico.
final class DiagnosticProviderObserver extends ProviderObserver {
  final DiagnosticLog log;
  const DiagnosticProviderObserver(this.log);

  @override
  void providerDidFail(
    ProviderObserverContext context,
    Object error,
    StackTrace stackTrace,
  ) {
    final name = context.provider.name ?? context.provider.runtimeType;
    unawaited(log.record(error, stackTrace, source: 'provider $name'));
  }
}
