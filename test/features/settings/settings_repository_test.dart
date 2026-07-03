import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/features/reports/domain/bucket_breakdown.dart';
import 'package:guaca/features/settings/data/settings_repository.dart';

void main() {
  late AppDatabase db;
  late SettingsRepository repo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = SettingsRepository(db);
  });

  tearDown(() => db.close());

  test('ingreso manual: ausente → set → clear', () async {
    expect(await repo.watchManualMonthlyIncome().first, isNull);

    await repo.setManualMonthlyIncome(2500000);
    expect(await repo.watchManualMonthlyIncome().first, 2500000);

    // Upsert: vuelve a fijar sin duplicar fila.
    await repo.setManualMonthlyIncome(3000000);
    expect(await repo.watchManualMonthlyIncome().first, 3000000);
    expect((await db.select(db.userSettings).get()).length, 1);

    await repo.clearManualMonthlyIncome();
    expect(await repo.watchManualMonthlyIncome().first, isNull);
  });

  test('suscripciones descartadas: dismiss idempotente y valor corrupto seguro',
      () async {
    expect(await repo.watchDismissedSubscriptions().first, isEmpty);

    await repo.dismissSubscription('netflix');
    await repo.dismissSubscription('spotify');
    await repo.dismissSubscription('netflix'); // idempotente
    expect(await repo.watchDismissedSubscriptions().first,
        {'netflix', 'spotify'});
    // Una sola fila: la lista viaja como JSON en un único ajuste.
    expect((await db.select(db.userSettings).get()).length, 1);

    // Un valor corrupto degrada a "ninguna descartada" (mejor volver a
    // sugerir que crashear la tarjeta de Reportes).
    await db.into(db.userSettings).insertOnConflictUpdate(
          UserSettingsCompanion.insert(
              key: 'subscriptions.dismissed', value: 'no-json{'),
        );
    expect(await repo.watchDismissedSubscriptions().first, isEmpty);
  });

  test('undismiss revierte el descarte (el "Deshacer" del SnackBar)', () async {
    await repo.dismissSubscription('netflix');
    await repo.dismissSubscription('spotify');
    await repo.undismissSubscription('netflix');
    expect(await repo.watchDismissedSubscriptions().first, {'spotify'});

    // Quitar la última clave borra la fila (vuelve al estado "sin ajuste").
    await repo.undismissSubscription('spotify');
    expect(await repo.watchDismissedSubscriptions().first, isEmpty);
    expect((await db.select(db.userSettings).get()), isEmpty);

    // Deshacer algo no descartado es inofensivo.
    await repo.undismissSubscription('fantasma');
    expect(await repo.watchDismissedSubscriptions().first, isEmpty);
  });

  test('preset de cubos: default 50/30/20 → set 70/20/10', () async {
    expect(await repo.watchBucketPreset().first, BucketPreset.fiftyThirtyTwenty);
    await repo.setBucketPreset(BucketPreset.seventyTwentyTen);
    expect(await repo.watchBucketPreset().first, BucketPreset.seventyTwentyTen);
  });

  test('fondo de emergencia: meses (default 6) y cuenta ligada', () async {
    expect(await repo.watchEmergencyMonths().first,
        SettingsRepository.emergencyMonthsDefault);
    await repo.setEmergencyMonths(9);
    expect(await repo.watchEmergencyMonths().first, 9);

    expect(await repo.watchEmergencyAccountId().first, isNull);
    await repo.setEmergencyAccountId(42);
    expect(await repo.watchEmergencyAccountId().first, 42);
    // Desligar vuelve a null (sumar todas las de ahorro).
    await repo.setEmergencyAccountId(null);
    expect(await repo.watchEmergencyAccountId().first, isNull);
  });
}
