import 'package:drift/drift.dart';
import 'package:guaca/core/database/app_database.dart';

/// Acceso a los **snapshots mensuales de patrimonio neto** (N36/N37 Etapa 4).
///
/// El patrimonio histórico no se reconstruye: se **guarda** el valor real una vez
/// por mes. [recordSnapshot] hace upsert del mes (el del mes en curso se actualiza
/// con cada cambio; los pasados quedan congelados). [watchRecentSnapshots] alimenta
/// el gráfico de Reportes.
class NetWorthRepository {
  final AppDatabase _db;

  NetWorthRepository(this._db);

  /// Normaliza una fecha al **primer día de su mes** (la clave del snapshot).
  static DateTime monthKey(DateTime d) => DateTime(d.year, d.month);

  /// Registra (o actualiza) el patrimonio del mes de [month]. Idempotente por el
  /// `UNIQUE(month)`: llamarlo muchas veces en el mismo mes solo refresca el valor
  /// y `capturedAt`, no crea filas nuevas.
  Future<void> recordSnapshot(DateTime month, int netWorth) {
    final key = monthKey(month);
    return _db.into(_db.netWorthSnapshots).insert(
          NetWorthSnapshotsCompanion.insert(
            month: key,
            netWorth: netWorth,
            capturedAt: Value(DateTime.now()),
          ),
          onConflict: DoUpdate(
            (_) => NetWorthSnapshotsCompanion(
              netWorth: Value(netWorth),
              capturedAt: Value(DateTime.now()),
            ),
            target: [_db.netWorthSnapshots.month],
          ),
        );
  }

  /// Los snapshots de los últimos [months] meses (incluido el actual), del más
  /// viejo al más nuevo, para el gráfico de tendencia. Reactivo.
  Stream<List<NetWorthSnapshot>> watchRecentSnapshots({int months = 12}) {
    final now = DateTime.now();
    final from = DateTime(now.year, now.month - (months - 1));
    return (_db.select(_db.netWorthSnapshots)
          ..where((s) => s.month.isBiggerOrEqualValue(from))
          ..orderBy([(s) => OrderingTerm.asc(s.month)]))
        .watch();
  }
}
