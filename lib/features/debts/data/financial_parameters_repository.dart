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
  Stream<double?> watchValueFor(String key, {DateTime? on}) {
    final date = on ?? DateTime.now();
    return (_db.select(_db.financialParameters)
          ..where((p) =>
              p.key.equals(key) & p.effectiveFrom.isSmallerOrEqualValue(date))
          ..orderBy([(p) => OrderingTerm.desc(p.effectiveFrom)])
          ..limit(1))
        .watchSingleOrNull()
        .map((row) => row?.value);
  }
}
