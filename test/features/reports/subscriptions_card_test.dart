import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:guaca/features/reports/domain/subscription_detector.dart';
import 'package:guaca/features/reports/presentation/subscription_providers.dart';
import 'package:guaca/features/reports/presentation/widgets/subscriptions_card.dart';
import 'package:guaca/features/settings/data/settings_repository.dart';

/// Doble del repo de ajustes: graba los descartes sin tocar la BD (una BD real
/// dentro de testWidgets se cuelga en la zona fake-async — lección Slice 4).
class _FakeSettings extends SettingsRepository {
  _FakeSettings(super.db);
  final dismissed = <String>[];
  final undismissed = <String>[];

  @override
  Future<void> dismissSubscription(String key) async => dismissed.add(key);

  @override
  Future<void> undismissSubscription(String key) async =>
      undismissed.add(key);
}

void main() {
  SubscriptionSuspect suspect(String name, int amount, {int months = 3}) =>
      SubscriptionSuspect(
        key: name.toLowerCase(),
        name: name,
        typicalAmount: amount,
        monthsSeen: months,
        lastSeen: DateTime(2026, 6, 5),
      );

  late _FakeSettings settings;

  Future<void> pump(
    WidgetTester tester,
    List<SubscriptionSuspect> suspects,
  ) async {
    settings = _FakeSettings(AppDatabase(NativeDatabase.memory()));
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          subscriptionSuspectsProvider.overrideWith((ref) => suspects),
          settingsRepositoryProvider.overrideWithValue(settings),
        ],
        child: const MaterialApp(
          home: Scaffold(body: SubscriptionsCard()),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('muestra los sospechosos con monto típico y meses vistos',
      (tester) async {
    await pump(tester, [
      suspect('Netflix', 30000),
      suspect('Spotify', 16900, months: 4),
    ]);

    expect(find.text('Posibles suscripciones'), findsOneWidget);
    expect(find.text('Netflix'), findsOneWidget);
    expect(find.text('Spotify'), findsOneWidget);
    expect(find.textContaining('/mes · lleva 3 meses'), findsOneWidget);
    // Calmada: pregunta, no regaña; y cada fila se puede descartar.
    expect(find.textContaining('¿Todavía las usas?'), findsOneWidget);
    expect(find.text('Ya la revisé'), findsNWidgets(2));
  });

  testWidgets('"Ya la revisé" descarta y el SnackBar ofrece Deshacer',
      (tester) async {
    await pump(tester, [suspect('Netflix', 30000)]);

    await tester.tap(find.text('Ya la revisé'));
    await tester.pumpAndSettle();
    expect(settings.dismissed, ['netflix']);
    expect(find.textContaining('no se volverá a sugerir'), findsOneWidget);

    await tester.tap(find.text('Deshacer'));
    await tester.pumpAndSettle();
    expect(settings.undismissed, ['netflix']);
  });

  testWidgets('con más de 5 sospechosos, muestra los 5 más caros y "y N más"',
      (tester) async {
    await pump(tester, [
      for (var i = 0; i < 7; i++) suspect('Servicio $i', 90000 - i * 1000),
    ]);
    expect(find.text('Ya la revisé'), findsNWidgets(5));
    expect(find.text('y 2 más'), findsOneWidget);
    expect(find.text('Servicio 6'), findsNothing); // el más barato, fuera
  });

  testWidgets('sin sospechosos, la tarjeta no aparece', (tester) async {
    await pump(tester, const []);
    expect(find.byType(Card), findsNothing);
    expect(find.text('Posibles suscripciones'), findsNothing);
  });
}
