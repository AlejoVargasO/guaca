import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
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
}
