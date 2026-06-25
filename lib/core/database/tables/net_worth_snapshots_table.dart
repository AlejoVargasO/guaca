import 'package:drift/drift.dart';

/// **Foto mensual del patrimonio neto** (activos − deudas − pendiente de compras a
/// cuotas), un registro por mes (N36/N37 Etapa 4). El patrimonio histórico no se
/// puede reconstruir exacto desde los movimientos (hay ediciones manuales de saldo,
/// saldos de apertura y split capital/interés de las cuotas), así que se **guarda**
/// el valor real: la app hace upsert del mes en curso al cargar, y los meses pasados
/// quedan congelados. La pestaña Reportes pinta la tendencia.
class NetWorthSnapshots extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Primer día del mes que representa. **Único**: un solo snapshot por mes (el del
  /// mes en curso se actualiza con cada cambio del patrimonio; los pasados se
  /// congelan en su último valor).
  DateTimeColumn get month => dateTime().unique()();

  /// Patrimonio neto en pesos enteros al capturarlo. **Puede ser negativo** (deudas
  /// > activos).
  IntColumn get netWorth => integer()();

  DateTimeColumn get capturedAt => dateTime().withDefault(currentDateAndTime)();
}
