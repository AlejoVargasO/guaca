import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/features/reports/domain/bucket_breakdown.dart';

/// Acceso a los ajustes locales del usuario ([UserSettings]).
///
/// Guarda valores sueltos como texto (un par clave→valor por ajuste): el
/// **ingreso mensual fijado a mano** (DTI híbrido), el estado del tutorial y el
/// **preset de cubos 50/30/20**. Cada lectura interpreta el texto a su tipo.
class SettingsRepository {
  final AppDatabase _db;

  SettingsRepository(this._db);

  /// Clave del ingreso mensual neto puesto a mano. Ausente = usar el derivado.
  static const _incomeKey = 'income.monthly';

  /// Clave del tour de bienvenida: 'true' cuando el usuario ya lo vio o lo
  /// saltó. Ausente/'false' = mostrarlo en el próximo arranque.
  static const _tutorialKey = 'tutorial.completed';

  /// Clave del preset 50/30/20 vs 70/20/10 (guarda el `name` del enum).
  static const _bucketPresetKey = 'bucket.preset';

  /// ¿El usuario ya vio (o saltó) el tutorial? Para decidir si se muestra al
  /// arrancar. Lectura puntual (no stream): solo se consulta una vez al inicio.
  Future<bool> isTutorialCompleted() async {
    final row = await (_db.select(_db.userSettings)
          ..where((s) => s.key.equals(_tutorialKey)))
        .getSingleOrNull();
    return row?.value == 'true';
  }

  /// Marca el tutorial como visto/saltado (o lo reabre con [done] = false).
  Future<void> setTutorialCompleted(bool done) {
    return _db.into(_db.userSettings).insertOnConflictUpdate(
          UserSettingsCompanion.insert(
            key: _tutorialKey,
            value: done.toString(),
          ),
        );
  }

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

  /// Stream del preset de cubos. Default 50/30/20 si nunca se ha elegido.
  Stream<BucketPreset> watchBucketPreset() {
    return (_db.select(_db.userSettings)
          ..where((s) => s.key.equals(_bucketPresetKey)))
        .watchSingleOrNull()
        .map((row) => BucketPreset.fromName(row?.value));
  }

  /// Fija el preset de cubos (upsert; guarda el `name` del enum).
  Future<void> setBucketPreset(BucketPreset preset) {
    return _db.into(_db.userSettings).insertOnConflictUpdate(
          UserSettingsCompanion.insert(
            key: _bucketPresetKey,
            value: preset.name,
          ),
        );
  }
}
