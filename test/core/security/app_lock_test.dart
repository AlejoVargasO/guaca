import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/security/app_lock.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:guaca/features/settings/data/settings_repository.dart';

/// Doble del repo de ajustes: el auto-saneo del gate escribe el toggle sin
/// tocar una BD real (que en la zona fake-async del test se cuelga/lanza).
class _FakeSettings extends SettingsRepository {
  _FakeSettings() : super(AppDatabase(NativeDatabase.memory()));
  final appLockWrites = <bool>[];

  @override
  Future<void> setAppLock(bool enabled) async => appLockWrites.add(enabled);
}

/// Doble del servicio: controla soporte y resultado sin tocar local_auth.
/// `supported` es tri-estado como el real: null = la consulta falló (M15).
class _FakeAuth extends AppLockService {
  bool? supported;
  bool result;
  int authCalls = 0;

  _FakeAuth({this.supported = true, this.result = true});

  @override
  Future<bool?> isSupported() async => supported;

  @override
  Future<bool> authenticate() async {
    authCalls++;
    return result;
  }
}

/// Contenido con estado: si el gate lo desmonta al bloquear, el contador
/// vuelve a 0 (el bug H6: perder rutas/formularios en cada bloqueo).
class _Counter extends StatefulWidget {
  const _Counter();
  @override
  State<_Counter> createState() => _CounterState();
}

class _CounterState extends State<_Counter> {
  int n = 0;
  @override
  Widget build(BuildContext context) => Material(
        child: TextButton(
          onPressed: () => setState(() => n++),
          child: Text('n=$n'),
        ),
      );
}

void main() {
  late _FakeSettings settings;

  Future<void> pump(
    WidgetTester tester, {
    required bool enabled,
    required _FakeAuth auth,
  }) async {
    settings = _FakeSettings();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appLockEnabledProvider.overrideWith((ref) => Stream.value(enabled)),
          appLockServiceProvider.overrideWithValue(auth),
          settingsRepositoryProvider.overrideWithValue(settings),
        ],
        child: const MaterialApp(
          // Un Scaffold real como contenido: el aviso del auto-saneo (SnackBar)
          // necesita uno registrado en el ScaffoldMessenger para mostrarse.
          home: AppLockGate(child: Scaffold(body: Text('CONTENIDO'))),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('sin bloqueo activado, el contenido pasa directo',
      (tester) async {
    await pump(tester, enabled: false, auth: _FakeAuth());
    expect(find.text('CONTENIDO'), findsOneWidget);
    expect(find.text('Guaca está bloqueada'), findsNothing);
  });

  testWidgets('con bloqueo: cubre el contenido y desbloquea al autenticar',
      (tester) async {
    // La autenticación automática del arranque FALLA (usuario canceló): la
    // pantalla de bloqueo queda esperando.
    final auth = _FakeAuth(result: false);
    await pump(tester, enabled: true, auth: auth);
    // El contenido queda MONTADO (no se desmonta el árbol, H6) pero TAPADO:
    // la cortina opaca está encima y el contenido no es alcanzable al tacto.
    expect(find.text('CONTENIDO'), findsOneWidget);
    expect(find.text('CONTENIDO').hitTestable(), findsNothing);
    expect(find.text('Guaca está bloqueada'), findsOneWidget);
    expect(auth.authCalls, 1); // se disparó sola al aparecer

    // Reintento manual, esta vez el sistema verifica.
    auth.result = true;
    await tester.tap(find.text('Desbloquear'));
    await tester.pumpAndSettle();
    expect(find.text('CONTENIDO').hitTestable(), findsOneWidget);
    expect(find.text('Guaca está bloqueada'), findsNothing);
  });

  testWidgets('bloquear NO desmonta el contenido: el estado sobrevive (H6)',
      (tester) async {
    // El bug: el gate hacía swap child ↔ pantalla verde, destruyendo el
    // Navigator (rutas imperativas, formularios, el flujo de restaurar
    // respaldo). Ahora la cortina TAPA sin desmontar.
    final auth = _FakeAuth();
    settings = _FakeSettings();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appLockEnabledProvider.overrideWith((ref) => Stream.value(true)),
          appLockServiceProvider.overrideWithValue(auth),
          settingsRepositoryProvider.overrideWithValue(settings),
        ],
        child: const MaterialApp(home: AppLockGate(child: _Counter())),
      ),
    );
    await tester.pumpAndSettle(); // el prompt de arranque autentica OK
    await tester.tap(find.text('n=0'));
    await tester.pump();
    expect(find.text('n=1'), findsOneWidget);

    // Segundo plano (se bloquea) → vuelta (el prompt falla: sigue tapado).
    auth.result = false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(find.text('Guaca está bloqueada'), findsOneWidget);
    expect(find.text('n=1'), findsOneWidget); // montado, con su estado

    // Desbloquear: el contador NO volvió a 0 (el estado sobrevivió).
    auth.result = true;
    await tester.tap(find.text('Desbloquear'));
    await tester.pumpAndSettle();
    expect(find.text('n=1').hitTestable(), findsOneWidget);
  });

  testWidgets(
      'si el equipo YA no puede autenticar, no deja al dueño por fuera',
      (tester) async {
    // Quitar huella y PIN del teléfono no debe volver los datos inaccesibles.
    final auth = _FakeAuth(supported: false);
    await pump(tester, enabled: true, auth: auth);
    expect(find.text('CONTENIDO').hitTestable(), findsOneWidget);
    expect(auth.authCalls, 0); // ni intenta: desbloquea por no-soporte
    expect(settings.appLockWrites, [false]); // y auto-sanea el ajuste
    // Y avisa que el bloqueo quedó desactivado (que el dueño no crea que
    // sigue protegido).
    expect(find.textContaining('se desactivó'), findsOneWidget);
    // Drena el timer del SnackBar (si no, el test termina con timer pendiente).
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets(
      'si la CONSULTA de soporte FALLA, no auto-apaga: fail-closed (M15)',
      (tester) async {
    // Un PlatformException transitorio (OEM, binder) NO es "el equipo no tiene
    // huella ni PIN": apagar el ajuste degradaría la seguridad en silencio y
    // para siempre. Se queda bloqueada y se intenta autenticar igual.
    final auth = _FakeAuth(supported: null, result: false);
    await pump(tester, enabled: true, auth: auth);
    expect(find.text('Guaca está bloqueada'), findsOneWidget);
    expect(find.text('CONTENIDO').hitTestable(), findsNothing);
    expect(settings.appLockWrites, isEmpty); // el ajuste NO se tocó
    expect(auth.authCalls, 1); // sí intenta autenticar (puede funcionar)
  });

  testWidgets('activar el bloqueo EN CALIENTE no pide segundo prompt ni tapa',
      (tester) async {
    // El usuario acaba de autenticarse en Ajustes para encender el toggle: la
    // sesión ya está verificada; el bloqueo aplica desde el próximo paso a
    // segundo plano (review F3).
    final auth = _FakeAuth();
    final controller = StreamController<bool>();
    addTearDown(controller.close);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appLockEnabledProvider.overrideWith((ref) => controller.stream),
          appLockServiceProvider.overrideWithValue(auth),
          settingsRepositoryProvider.overrideWithValue(_FakeSettings()),
        ],
        child: const MaterialApp(home: AppLockGate(child: Text('CONTENIDO'))),
      ),
    );
    controller.add(false);
    await tester.pumpAndSettle();
    expect(find.text('CONTENIDO'), findsOneWidget);

    controller.add(true); // toggle encendido en esta sesión
    await tester.pumpAndSettle();
    expect(find.text('CONTENIDO'), findsOneWidget); // sin pantalla verde
    expect(auth.authCalls, 0); // sin segundo prompt
  });

  testWidgets('al volver de segundo plano re-bloquea y auto-pregunta UNA vez',
      (tester) async {
    final auth = _FakeAuth(result: false); // el arranque en frío se cancela
    await pump(tester, enabled: true, auth: auth);
    expect(auth.authCalls, 1);
    auth.result = true;
    await tester.tap(find.text('Desbloquear'));
    await tester.pumpAndSettle();
    expect(find.text('CONTENIDO'), findsOneWidget);

    // Segundo plano → vuelta: se cubre y la autenticación se dispara sola.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(auth.authCalls, 3); // frío(1) + manual(2) + resume(3), sin bucle
    expect(find.text('CONTENIDO'), findsOneWidget);
  });
}
