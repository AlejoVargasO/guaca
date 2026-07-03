import 'dart:developer' as developer;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';

import 'package:guaca/features/debts/presentation/debt_providers.dart';

/// Envoltorio fino sobre `local_auth`: el sistema pide huella/cara o el
/// PIN/patrón del teléfono (no inventamos un PIN propio: el del sistema es más
/// seguro y no se olvida). Inyectable para poder fingirlo en tests.
class AppLockService {
  final LocalAuthentication _auth = LocalAuthentication();

  /// ¿El dispositivo puede autenticar? (biometría O credencial del equipo).
  Future<bool> isSupported() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  /// Pide autenticación al sistema. `true` si el usuario se verificó.
  Future<bool> authenticate() async {
    try {
      return await _auth.authenticate(
        localizedReason: 'Desbloquea Guaca',
        options: const AuthenticationOptions(
          stickyAuth: true, // sobrevive a un paso corto por segundo plano
          // biometricOnly: false (default): permite el PIN/patrón del equipo.
        ),
      );
    } catch (e, s) {
      developer.log('Fallo autenticando el bloqueo de app',
          name: 'guaca', error: e, stackTrace: s);
      return false;
    }
  }
}

final appLockServiceProvider = Provider<AppLockService>((ref) {
  return AppLockService();
});

/// ¿El bloqueo está activado en Ajustes?
final appLockEnabledProvider = StreamProvider<bool>((ref) {
  return ref.watch(settingsRepositoryProvider).watchAppLock();
});

/// ¿El equipo soporta autenticación? (para habilitar el toggle de Ajustes).
/// `autoDispose`: se re-consulta al reentrar a Ajustes — si el usuario registra
/// una huella con la app abierta, no queda cacheado un "no" para siempre.
final appLockSupportedProvider = FutureProvider.autoDispose<bool>((ref) {
  return ref.watch(appLockServiceProvider).isSupported();
});

/// Compuerta de bloqueo: envuelve TODA la app (va en el `builder` del
/// MaterialApp). Con el bloqueo activado, cubre el contenido al arrancar y al
/// volver de segundo plano hasta que el sistema autentique. Calmada: pantalla
/// verde de marca con un botón; la autenticación se dispara sola al aparecer.
///
/// Limitación conocida y aceptada (modelo de amenaza = fisgón casual): la
/// MINIATURA del conmutador de apps muestra el último frame renderizado antes
/// de pausar (Flutter no produce un frame nuevo al pausar), así que los saldos
/// pueden verse ahí. Cerrarlo del todo exige FLAG_SECURE (MethodChannel
/// nativo), que además bloquearía las capturas de pantalla del usuario —
/// diferido a propósito.
class AppLockGate extends ConsumerStatefulWidget {
  final Widget child;

  const AppLockGate({super.key, required this.child});

  @override
  ConsumerState<AppLockGate> createState() => _AppLockGateState();
}

class _AppLockGateState extends ConsumerState<AppLockGate>
    with WidgetsBindingObserver {
  /// null = aún no decidimos (esperando saber si el bloqueo está activado).
  bool? _locked;
  bool _authInFlight = false;

  /// Ya se disparó el prompt automático de ESTE ciclo de bloqueo. Evita el
  /// bucle conocido de local_auth en Android: cancelar el BiometricPrompt
  /// produce inactive→resumed, y un resumed→prompt ingenuo lo re-mostraría al
  /// instante (review F3).
  bool _autoPrompted = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Al irse a segundo plano se vuelve a bloquear (si el bloqueo está activo).
    // `inactive` NO cuenta: se dispara con la cortina de notificaciones o el
    // propio diálogo biométrico y bloquearía en falso.
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      final enabled = ref.read(appLockEnabledProvider).value ?? false;
      if (enabled && _locked == false) {
        _autoPrompted = false; // el próximo resume puede auto-preguntar
        setState(() => _locked = true);
      }
    }
    // Al VOLVER, la autenticación se dispara sola (igual que en frío): el
    // camino más frecuente no debe exigir un toque extra. _autoPrompted evita
    // re-mostrar un prompt que el usuario acaba de cancelar (review F3).
    if (state == AppLifecycleState.resumed &&
        _locked == true &&
        !_autoPrompted) {
      _autoPrompted = true;
      _unlock();
    }
  }

  Future<void> _unlock() async {
    if (_authInFlight) return;
    _authInFlight = true;
    try {
      final service = ref.read(appLockServiceProvider);
      // Si el equipo YA no puede autenticar (quitaron la huella y el PIN), no
      // dejamos al usuario afuera de SUS datos para siempre: se abre y además
      // se APAGA el ajuste (auto-saneo: sin esto, cada arranque parpadeaba la
      // pantalla verde para siempre — review F3). Re-activarlo exigirá
      // autenticarse de nuevo, como siempre.
      if (!await service.isSupported()) {
        try {
          await ref.read(settingsRepositoryProvider).setAppLock(false);
        } catch (_) {}
        if (mounted) setState(() => _locked = false);
        return;
      }
      final ok = await service.authenticate();
      if (ok && mounted) setState(() => _locked = false);
    } finally {
      _authInFlight = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabledAsync = ref.watch(appLockEnabledProvider);
    // Aún no sabemos si hay bloqueo: no mostrar el contenido (sería un vistazo
    // gratis en frío). Es un frame o dos de verde de marca. Un ERROR del
    // stream cuenta como "sin bloqueo": mejor abrir que dejar la app en verde
    // para siempre (los datos igual están en el equipo del dueño).
    if (enabledAsync.isLoading) {
      return const ColoredBox(color: Color(0xFF087443));
    }
    final enabled = enabledAsync.value ?? false;
    if (!enabled) {
      // OJO: false, no null. Si el bloqueo se ACTIVA en caliente (toggle de
      // Ajustes o un respaldo restaurado que lo traiga), la sesión ya está
      // desbloqueada: no se pide un SEGUNDO prompt ni se tapa la pantalla —
      // el bloqueo aplica desde el próximo paso a segundo plano (review F3).
      _locked = false;
      return widget.child;
    }

    // Primer build con bloqueo activo (arranque en frío): arranca bloqueado y
    // pide autenticación sola.
    if (_locked == null) {
      _locked = true;
      _autoPrompted = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
    }
    if (_locked == false) return widget.child;

    return _LockScreen(onUnlock: _unlock);
  }
}

class _LockScreen extends StatelessWidget {
  final VoidCallback onUnlock;

  const _LockScreen({required this.onUnlock});

  @override
  Widget build(BuildContext context) {
    const green = Color(0xFF087443);
    return Scaffold(
      backgroundColor: green,
      body: SafeArea(
        child: Center(
          child: Padding(
            // Con fuente accesible escalada, el texto no debe pegar al borde.
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(Icons.lock_outline, size: 56, color: Colors.white70),
                const SizedBox(height: 16),
                Text(
                  'Guaca está bloqueada',
                  style: Theme.of(context)
                      .textTheme
                      .titleLarge
                      ?.copyWith(color: Colors.white),
                ),
                const SizedBox(height: 8),
                // Blanco puro (AA 5.85:1 sobre el verde; white70 daba 3.7:1) y
                // sin salto de línea forzado (pelea con el wrap accesible).
                const Text(
                  'Tus datos son tuyos: desbloquea con tu huella o el PIN del teléfono.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white),
                ),
                const SizedBox(height: 24),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: green,
                  ),
                  onPressed: onUnlock,
                  // Neutral: el desbloqueo también acepta PIN/patrón/cara.
                  icon: const Icon(Icons.lock_open),
                  label: const Text('Desbloquear'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
