import 'package:drift/drift.dart';
import 'package:guaca/core/database/app_database.dart';

/// Acceso a los parámetros financieros con **vigencia por fecha**.
///
/// "Vigente en F" = la fila de esa `key` con la `effectiveFrom` más reciente que
/// sea ≤ F. Así la usura de junio aplica del 1-jun en adelante hasta que entre
/// la de julio.
class FinancialParametersRepository {
  final AppDatabase _db;

  FinancialParametersRepository(this._db);

  /// Stream del valor vigente de [key] en [on] (por defecto, hoy). Re-emite si
  /// el servidor (Fase 7) inserta un valor más nuevo.
  ///
  /// "Vigente" = la fila con `effectiveFrom` más reciente que sea ≤ [on]. Si
  /// NINGUNA es aún vigente (p. ej. el reloj del equipo quedó atrasado antes de
  /// la fecha de la primera tasa sembrada), cae a la más antigua disponible en
  /// vez de devolver `null` y dejar la app sin tasas/alertas (hallazgo medium).
  Stream<double?> watchValueFor(String key, {DateTime? on}) {
    final date = on ?? DateTime.now();
    return (_db.select(_db.financialParameters)
          ..where((p) => p.key.equals(key))
          ..orderBy([(p) => OrderingTerm.asc(p.effectiveFrom)]))
        .watch()
        .map((rows) {
          if (rows.isEmpty) return null;
          // La más reciente con effectiveFrom ≤ date (las filas vienen ascendentes).
          double? value;
          for (final row in rows) {
            if (!row.effectiveFrom.isAfter(date)) value = row.value;
          }
          // Ninguna vigente todavía → fallback a la más antigua sembrada.
          return value ?? rows.first.value;
        });
  }

  /// Fija/actualiza el valor de [key] con vigencia [effectiveFrom] (upsert sobre
  /// la PK key+effectiveFrom). Entrada MANUAL del usuario: permite actualizar la
  /// usura/UVT cuando la SFC publica una nueva sin esperar al backend (Fase 7).
  /// H12: la app sembraba un valor fijo de jun-2026 que se volvía obsoleto.
  Future<void> setParameter({
    required String key,
    required DateTime effectiveFrom,
    required double value,
    String? label,
  }) {
    return _db
        .into(_db.financialParameters)
        .insertOnConflictUpdate(
          FinancialParametersCompanion.insert(
            key: key,
            effectiveFrom: DateTime(
              effectiveFrom.year,
              effectiveFrom.month,
              effectiveFrom.day,
            ),
            value: value,
            label: Value(label),
          ),
        );
  }
}
