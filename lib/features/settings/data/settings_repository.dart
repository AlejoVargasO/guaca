import 'dart:convert';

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

  /// Meses de cobertura del fondo de emergencia (default 6).
  static const _emergencyMonthsKey = 'emergency.months';

  /// Id de la cuenta de ahorro ligada al fondo (ausente = sumar todas las de ahorro).
  static const _emergencyAccountKey = 'emergency.accountId';

  /// Meses de cobertura del fondo de emergencia por defecto (recomendación Colombia).
  static const emergencyMonthsDefault = 6;

  /// Bloqueo de la app con huella/PIN del sistema ('true'/'false'; default off).
  static const _appLockKey = 'security.appLock';

  /// Claves de "posibles suscripciones" que el usuario ya revisó y descartó
  /// ("ya la revisé"). Lista JSON de strings en un solo ajuste — la única
  /// clave con valor compuesto; sin esquema nuevo (Oleada 2, slice 5).
  static const _dismissedSubsKey = 'subscriptions.dismissed';

  /// Tarjeta "Primeros pasos" del Inicio: 'true' cuando el usuario la completó
  /// o la descartó — no volver a mostrarla nunca (aunque después borre datos).
  static const _firstStepsKey = 'onboarding.firstSteps.dismissed';

  /// Actualización automática de tasas por internet ('true'/'false').
  /// APAGADA por defecto: la política de privacidad (§9) exige que cualquier
  /// función con transmisión sea opt-in explícito.
  static const _ratesAutoUpdateKey = 'rates.autoUpdate';

  /// Fecha (ISO) del último INTENTO de consulta de tasas (para el tope de
  /// 1 intento al día).
  static const _ratesLastCheckKey = 'rates.lastCheck';

  /// Stream del opt-in de actualización de tasas (default: apagado).
  Stream<bool> watchRatesAutoUpdate() {
    return (_db.select(_db.userSettings)
          ..where((s) => s.key.equals(_ratesAutoUpdateKey)))
        .watchSingleOrNull()
        .map((row) => row?.value == 'true');
  }

  /// Lectura puntual del opt-in (para el hook de arranque).
  Future<bool> isRatesAutoUpdateEnabled() async {
    final row = await (_db.select(
      _db.userSettings,
    )..where((s) => s.key.equals(_ratesAutoUpdateKey))).getSingleOrNull();
    return row?.value == 'true';
  }

  /// Activa/desactiva la actualización automática de tasas (upsert).
  Future<void> setRatesAutoUpdate(bool enabled) {
    return _db
        .into(_db.userSettings)
        .insertOnConflictUpdate(
          UserSettingsCompanion.insert(
            key: _ratesAutoUpdateKey,
            value: enabled.toString(),
          ),
        );
  }

  /// Fecha del último intento de consulta de tasas (`null` si nunca).
  Future<DateTime?> lastRatesCheck() async {
    final row = await (_db.select(
      _db.userSettings,
    )..where((s) => s.key.equals(_ratesLastCheckKey))).getSingleOrNull();
    return row == null ? null : DateTime.tryParse(row.value);
  }

  /// Registra el intento de consulta de tasas de hoy (upsert).
  Future<void> setLastRatesCheck(DateTime when) {
    return _db
        .into(_db.userSettings)
        .insertOnConflictUpdate(
          UserSettingsCompanion.insert(
            key: _ratesLastCheckKey,
            value: when.toIso8601String(),
          ),
        );
  }

  /// Stream del descarte de "Primeros pasos" (default: no descartada).
  Stream<bool> watchFirstStepsDismissed() {
    return (_db.select(_db.userSettings)
          ..where((s) => s.key.equals(_firstStepsKey)))
        .watchSingleOrNull()
        .map((row) => row?.value == 'true');
  }

  /// Marca "Primeros pasos" como completada/descartada (upsert).
  Future<void> setFirstStepsDismissed(bool dismissed) {
    return _db
        .into(_db.userSettings)
        .insertOnConflictUpdate(
          UserSettingsCompanion.insert(
            key: _firstStepsKey,
            value: dismissed.toString(),
          ),
        );
  }

  /// ¿El usuario ya vio (o saltó) el tutorial? Para decidir si se muestra al
  /// arrancar. Lectura puntual (no stream): solo se consulta una vez al inicio.
  Future<bool> isTutorialCompleted() async {
    final row = await (_db.select(
      _db.userSettings,
    )..where((s) => s.key.equals(_tutorialKey))).getSingleOrNull();
    return row?.value == 'true';
  }

  /// Marca el tutorial como visto/saltado (o lo reabre con [done] = false).
  Future<void> setTutorialCompleted(bool done) {
    return _db
        .into(_db.userSettings)
        .insertOnConflictUpdate(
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
    return _db
        .into(_db.userSettings)
        .insertOnConflictUpdate(
          UserSettingsCompanion.insert(
            key: _incomeKey,
            value: pesos.toString(),
          ),
        );
  }

  /// Borra el ingreso manual → vuelve a usarse el derivado de los movimientos.
  Future<void> clearManualMonthlyIncome() {
    return (_db.delete(
      _db.userSettings,
    )..where((s) => s.key.equals(_incomeKey))).go();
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
    return _db
        .into(_db.userSettings)
        .insertOnConflictUpdate(
          UserSettingsCompanion.insert(
            key: _bucketPresetKey,
            value: preset.name,
          ),
        );
  }

  /// Stream de los meses de cobertura del fondo (default 6 si no se ha fijado).
  Stream<int> watchEmergencyMonths() {
    return (_db.select(
      _db.userSettings,
    )..where((s) => s.key.equals(_emergencyMonthsKey))).watchSingleOrNull().map(
      (row) => row == null
          ? emergencyMonthsDefault
          : (int.tryParse(row.value) ?? emergencyMonthsDefault),
    );
  }

  /// Fija los meses de cobertura del fondo (upsert).
  Future<void> setEmergencyMonths(int months) {
    return _db
        .into(_db.userSettings)
        .insertOnConflictUpdate(
          UserSettingsCompanion.insert(
            key: _emergencyMonthsKey,
            value: months.toString(),
          ),
        );
  }

  /// Stream del id de la cuenta de ahorro ligada al fondo. `null` = sin ligar
  /// (se suman todas las cuentas de ahorro).
  Stream<int?> watchEmergencyAccountId() {
    return (_db.select(_db.userSettings)
          ..where((s) => s.key.equals(_emergencyAccountKey)))
        .watchSingleOrNull()
        .map((row) => row == null ? null : int.tryParse(row.value));
  }

  /// Stream del bloqueo de app (default: apagado).
  Stream<bool> watchAppLock() {
    return (_db.select(_db.userSettings)
          ..where((s) => s.key.equals(_appLockKey)))
        .watchSingleOrNull()
        .map((row) => row?.value == 'true');
  }

  /// Activa/desactiva el bloqueo de app (upsert).
  Future<void> setAppLock(bool enabled) {
    return _db
        .into(_db.userSettings)
        .insertOnConflictUpdate(
          UserSettingsCompanion.insert(
            key: _appLockKey,
            value: enabled.toString(),
          ),
        );
  }

  /// Stream de las claves de posibles suscripciones descartadas. Un valor
  /// corrupto degrada a "ninguna descartada" (mejor re-sugerir que crashear).
  Stream<Set<String>> watchDismissedSubscriptions() {
    return (_db.select(_db.userSettings)
          ..where((s) => s.key.equals(_dismissedSubsKey)))
        .watchSingleOrNull()
        .map((row) => _decodeDismissed(row?.value));
  }

  static Set<String> _decodeDismissed(String? raw) {
    if (raw == null) return const {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const {};
      return {for (final e in decoded) e.toString()};
    } on FormatException {
      return const {};
    }
  }

  /// Descarta una posible suscripción por su clave normalizada (idempotente).
  /// En transacción: el read-modify-write de la lista JSON debe ser atómico o
  /// dos descartes rápidos (multi-touch) podrían perder uno (review).
  Future<void> dismissSubscription(String key) {
    return _db.transaction(() async {
      final current = _decodeDismissed(await _rawDismissed());
      if (current.contains(key)) return;
      await _writeDismissed({...current, key});
    });
  }

  /// Revierte un descarte (el "Deshacer" del SnackBar): la sugerencia vuelve a
  /// aparecer. Sin esto, un mis-tap silenciaba la suscripción para siempre.
  Future<void> undismissSubscription(String key) {
    return _db.transaction(() async {
      final current = _decodeDismissed(await _rawDismissed());
      if (!current.contains(key)) return;
      await _writeDismissed({...current}..remove(key));
    });
  }

  Future<String?> _rawDismissed() async {
    final row = await (_db.select(
      _db.userSettings,
    )..where((s) => s.key.equals(_dismissedSubsKey))).getSingleOrNull();
    return row?.value;
  }

  Future<void> _writeDismissed(Set<String> keys) {
    if (keys.isEmpty) {
      return (_db.delete(
        _db.userSettings,
      )..where((s) => s.key.equals(_dismissedSubsKey))).go();
    }
    return _db
        .into(_db.userSettings)
        .insertOnConflictUpdate(
          UserSettingsCompanion.insert(
            key: _dismissedSubsKey,
            value: jsonEncode(keys.toList()..sort()),
          ),
        );
  }

  /// Liga (o desliga, con [accountId] = null) una cuenta de ahorro al fondo.
  Future<void> setEmergencyAccountId(int? accountId) {
    if (accountId == null) {
      return (_db.delete(
        _db.userSettings,
      )..where((s) => s.key.equals(_emergencyAccountKey))).go();
    }
    return _db
        .into(_db.userSettings)
        .insertOnConflictUpdate(
          UserSettingsCompanion.insert(
            key: _emergencyAccountKey,
            value: accountId.toString(),
          ),
        );
  }
}
