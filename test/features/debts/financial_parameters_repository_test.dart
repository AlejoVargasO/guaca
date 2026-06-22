import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/features/debts/data/financial_parameters_repository.dart';

void main() {
  late AppDatabase db;
  late FinancialParametersRepository repo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = FinancialParametersRepository(db);
  });
  tearDown(() => db.close());

  test('setParameter (entrada manual) crea y actualiza el valor vigente (H12)',
      () async {
    // La siembra deja usura.consumo = 0.2879 vigente jun-2026.
    expect(await repo.watchValueFor('usura.consumo', on: DateTime(2026, 8)).first,
        0.2879);

    // El usuario registra la usura de agosto.
    await repo.setParameter(
      key: 'usura.consumo',
      effectiveFrom: DateTime(2026, 8, 1),
      value: 0.3000,
    );
    expect(await repo.watchValueFor('usura.consumo', on: DateTime(2026, 8, 15)).first,
        0.3000);
    // En julio sigue rigiendo la de junio.
    expect(await repo.watchValueFor('usura.consumo', on: DateTime(2026, 7, 15)).first,
        0.2879);
  });

  test('fallback: con el reloj antes de la vigencia usa la más antigua', () async {
    // Reloj atrasado a marzo 2026 (antes del 1-jun): antes devolvía null y la
    // app se quedaba sin tasas; ahora cae a la más antigua sembrada.
    final value =
        await repo.watchValueFor('usura.consumo', on: DateTime(2026, 3, 1)).first;
    expect(value, 0.2879);
  });
}
