import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/features/dashboard/presentation/widgets/first_steps_card.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:guaca/features/settings/data/settings_repository.dart';

/// Doble del repo de ajustes: captura los descartes sin tocar la BD real
/// (fake-async se cuelga con BD real en widget tests — CONCERNS).
class _FakeSettings extends SettingsRepository {
  _FakeSettings() : super(AppDatabase(NativeDatabase.memory()));
  final dismissWrites = <bool>[];

  @override
  Future<void> setFirstStepsDismissed(bool dismissed) async =>
      dismissWrites.add(dismissed);
}

FirstStepsState _state({
  bool ready = true,
  bool dismissed = false,
  bool hasAccount = false,
  bool hasMovement = false,
  bool hasBudget = false,
}) =>
    FirstStepsState(
      ready: ready,
      dismissed: dismissed,
      hasAccount: hasAccount,
      hasMovement: hasMovement,
      hasBudget: hasBudget,
    );

/// Estado mutable para simular transiciones (el usuario completa un paso).
class _FakeSteps extends Notifier<FirstStepsState> {
  final FirstStepsState initial;
  _FakeSteps(this.initial);
  @override
  FirstStepsState build() => initial;
  void set(FirstStepsState s) => state = s;
}

void main() {
  late _FakeSettings settings;
  late NotifierProvider<_FakeSteps, FirstStepsState> fake;
  late ProviderContainer container;

  Future<void> pump(WidgetTester tester, FirstStepsState initial) async {
    settings = _FakeSettings();
    fake = NotifierProvider<_FakeSteps, FirstStepsState>(
        () => _FakeSteps(initial));
    container = ProviderContainer(overrides: [
      firstStepsProvider.overrideWith((ref) => ref.watch(fake)),
      settingsRepositoryProvider.overrideWithValue(settings),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(
          home: Scaffold(body: FirstStepsCard()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('sin datos: muestra los 3 pasos pendientes', (tester) async {
    await pump(tester, _state());
    expect(find.text('Primeros pasos'), findsOneWidget);
    expect(find.text('Crea tu primera cuenta'), findsOneWidget);
    expect(find.text('Anota tu primer movimiento'), findsOneWidget);
    expect(find.text('Ponle tope a una categoría'), findsOneWidget);
    expect(find.byIcon(Icons.radio_button_unchecked), findsNWidgets(3));
    expect(find.byIcon(Icons.check_circle), findsNothing);
  });

  testWidgets('con cuenta creada: el primer paso queda marcado', (tester) async {
    await pump(tester, _state(hasAccount: true));
    expect(find.byIcon(Icons.check_circle), findsOneWidget);
    expect(find.byIcon(Icons.radio_button_unchecked), findsNWidgets(2));
    // El paso hecho pierde su subtítulo (ya no invita a nada).
    expect(find.text('Efectivo, banco o billetera.'), findsNothing);
  });

  testWidgets('descartada: no se muestra', (tester) async {
    await pump(tester, _state(dismissed: true));
    expect(find.text('Primeros pasos'), findsNothing);
  });

  testWidgets('cargando (streams en frío): no parpadea', (tester) async {
    await pump(tester, _state(ready: false));
    expect(find.text('Primeros pasos'), findsNothing);
  });

  testWidgets('todo hecho desde el arranque (respaldo restaurado): oculta sin celebrar',
      (tester) async {
    await pump(
        tester,
        _state(hasAccount: true, hasMovement: true, hasBudget: true));
    expect(find.text('Primeros pasos'), findsNothing);
    // Sin transición observada no hay SnackBar ni escritura (no vio la guía).
    expect(find.textContaining('¡Listo!'), findsNothing);
    expect(settings.dismissWrites, isEmpty);
  });

  testWidgets('completar el último paso celebra UNA vez y se despide para siempre',
      (tester) async {
    await pump(tester, _state(hasAccount: true, hasMovement: true));
    expect(find.text('Primeros pasos'), findsOneWidget);

    // El usuario crea su primer presupuesto: el estado transiciona a completo.
    container
        .read(fake.notifier)
        .set(_state(hasAccount: true, hasMovement: true, hasBudget: true));
    await tester.pumpAndSettle();

    expect(find.text('Primeros pasos'), findsNothing); // la tarjeta se fue
    expect(find.text('¡Listo! Guaca ya está andando con tus datos.'),
        findsOneWidget);
    expect(settings.dismissWrites, [true]); // persistido: no vuelve nunca
    // Drena el timer del SnackBar (si no, el test termina con timer pendiente).
    await tester.pump(const Duration(seconds: 5));
  });

  testWidgets('"Omitir" la despide persistentemente', (tester) async {
    await pump(tester, _state());
    await tester.tap(find.text('Omitir'));
    await tester.pump();
    expect(settings.dismissWrites, [true]);
  });
}
