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

  /// Normaliza una fecha a la **clave del mes**: el **mediodía UTC del día 1**.
  /// Anclar a mediodía UTC (no a medianoche local) hace la clave **independiente de
  /// la zona horaria**: Drift persiste el `DateTime` como epoch y lo relee en hora
  /// local, así que un offset de ±14h sobre mediodía nunca cruza a otro mes (el día
  /// puede moverse al 1 o al 2, pero el MES queda fijo). Sin esto, un cambio de
  /// zona entre grabaciones podía desplazar el mes y romper el `UNIQUE(month)`.
  static DateTime monthKey(DateTime d) => DateTime.utc(d.year, d.month, 1, 12);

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
    // Mismo anclaje (mediodía UTC) que la clave, para comparar manzanas con manzanas.
    final from = monthKey(DateTime(now.year, now.month - (months - 1)));
    return (_db.select(_db.netWorthSnapshots)
          ..where((s) => s.month.isBiggerOrEqualValue(from))
          ..orderBy([(s) => OrderingTerm.asc(s.month)]))
        .watch();
  }
}
