import 'package:drift/drift.dart';

import 'accounts_table.dart';

/// Metas de ahorro del usuario (sinking funds): "Viaje", "Carro", "Navidad"…
///
/// Cada meta tiene un monto objetivo y, opcional, una fecha límite (para sugerir
/// el aporte mensual). El **avance** se lee del saldo de la cuenta de ahorro
/// ligada ([accountId]). El fondo de emergencia es aparte (autocalculado), no una
/// fila de esta tabla.
class Goals extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get name => text().withLength(min: 1, max: 60)();

  /// Monto objetivo en pesos colombianos enteros.
  IntColumn get targetAmount => integer()();

  /// Fecha límite opcional: si está, el aporte sugerido se reparte hasta ella;
  /// si no, se usa un horizonte por defecto de 12 meses.
  DateTimeColumn get deadline => dateTime().nullable()();

  /// Cuenta de ahorro ligada de la que se lee el avance. `SetNull` al borrarla:
  /// la meta no queda huérfana, solo se queda sin cuenta (avance 0 hasta religar).
  @ReferenceName('goals')
  IntColumn get accountId => integer().nullable().references(
    Accounts,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// Meta archivada: se oculta sin borrar su historial.
  BoolColumn get archived => boolean().withDefault(const Constant(false))();

  /// Orden de aparición en la lista.
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}
