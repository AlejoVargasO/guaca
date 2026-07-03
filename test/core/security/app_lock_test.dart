import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/security/app_lock.dart';

/// Doble del servicio: controla soporte y resultado sin tocar local_auth.
class _FakeAuth extends AppLockService {
  bool supported;
  bool result;
  int authCalls = 0;

  _FakeAuth({this.supported = true, this.result = true});

  @override
  Future<bool> isSupported() async => supported;

  @override
  Future<bool> authenticate() async {
    authCalls++;
    return result;
  }
}

void main() {
  Future<void> pump(
    WidgetTester tester, {
    required bool enabled,
    required _FakeAuth auth,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appLockEnabledProvider.overrideWith((ref) => Stream.value(enabled)),
          appLockServiceProvider.overrideWithValue(auth),
        ],
        child: const MaterialApp(
          home: AppLockGate(child: Text('CONTENIDO')),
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
    expect(find.text('CONTENIDO'), findsNothing);
    expect(find.text('Guaca está bloqueada'), findsOneWidget);
    expect(auth.authCalls, 1); // se disparó sola al aparecer

    // Reintento manual, esta vez el sistema verifica.
    auth.result = true;
    await tester.tap(find.text('Desbloquear'));
    await tester.pumpAndSettle();
    expect(find.text('CONTENIDO'), findsOneWidget);
  });

  testWidgets(
      'si el equipo YA no puede autenticar, no deja al dueño por fuera',
      (tester) async {
    // Quitar huella y PIN del teléfono no debe volver los datos inaccesibles.
    final auth = _FakeAuth(supported: false);
    await pump(tester, enabled: true, auth: auth);
    expect(find.text('CONTENIDO'), findsOneWidget);
    expect(auth.authCalls, 0); // ni intenta: desbloquea por no-soporte
  });
}
