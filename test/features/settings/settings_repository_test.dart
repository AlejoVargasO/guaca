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
