import 'package:guaca/core/database/app_database.dart';

/// Acceso a los ajustes locales del usuario ([UserSettings]).
///
/// Por ahora guarda una sola cosa: el **ingreso mensual fijado a mano** que
/// sobrescribe al derivado de los movimientos (DTI híbrido). El valor se guarda
/// como texto; aquí se interpreta como entero de pesos.
class SettingsRepository {
  final AppDatabase _db;

  SettingsRepository(this._db);

  /// Clave del ingreso mensual neto puesto a mano. Ausente = usar el derivado.
  static const _incomeKey = 'income.monthly';

  /// Stream del ingreso manual (pesos). `null` si el usuario no lo ha fijado.
  Stream<int?> watchManualMonthlyIncome() {
    return (_db.select(_db.userSettings)
          ..where((s) => s.key.equals(_incomeKey)))
        .watchSingleOrNull()
        .map((row) => row == null ? null : int.tryParse(row.value));
  }

  /// Fija el ingreso mensual a mano (upsert).
  Future<void> setManualMonthlyIncome(int pesos) {
    return _db.into(_db.userSettings).insertOnConflictUpdate(
          UserSettingsCompanion.insert(
            key: _incomeKey,
            value: pesos.toString(),
          ),
        );
  }

  /// Borra el ingreso manual → vuelve a usarse el derivado de los movimientos.
  Future<void> clearManualMonthlyIncome() {
    return (_db.delete(_db.userSettings)
          ..where((s) => s.key.equals(_incomeKey)))
        .go();
  }
}
