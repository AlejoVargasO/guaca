import 'package:drift/drift.dart';

/// Dirección de la deuda informal, desde la perspectiva del usuario.
enum InformalDebtType { theyOweMe, iOweThem }

/// Frecuencia en la que se pacta la tasa del gota a gota. Se guarda tal cual la
/// entiende la gente (mensual/quincenal/...) y en dominio se convierte a E.A.
/// con interés COMPUESTO para concientizar (20% mensual ⇒ ~792% E.A.).
enum InterestFrequency { daily, weekly, biweekly, monthly }

/// Deudas **informales**: lo colombiano. Gota a gota (interés brutal), fiado /
/// préstamo familiar / vacas (sin interés, saldo corrido).
///
/// El SALDO no se guarda aquí: es **derivado** de [InformalDebtEntries] (suma de
/// movimientos), misma filosofía que el gasto de presupuestos. Así "saldo
/// corrido + abonos" sale gratis y queda el historial de cuándo me pagó / le
/// presté.
class InformalDebts extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get type => textEnum<InformalDebtType>()();

  /// "Doña Marta", "Mi primo Andrés". Sin tabla de contactos por ahora (KISS).
  TextColumn get personName => text().withLength(min: 1, max: 60)();

  TextColumn get description => text().nullable()();

  /// ¿Cobra/paga interés? Si false, es saldo corrido puro (fiado/familiar/vacas)
  /// y se ignoran interestRate/interestFrequency.
  BoolColumn get hasInterest => boolean().withDefault(const Constant(false))();

  /// Tasa por PERIODO como fracción (0.20 = 20% del periodo). Solo si hasInterest.
  RealColumn get interestRate => real().nullable()();

  TextColumn get interestFrequency =>
      textEnum<InterestFrequency>().nullable()();

  /// Saldada (te pagó todo / pagaste todo). No se borra: historial.
  BoolColumn get isPaid => boolean().withDefault(const Constant(false))();
  DateTimeColumn get settledAt => dateTime().nullable()();

  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}

/// Movimientos de una deuda informal (saldo corrido). El saldo de la deuda =
/// suma de `amount` de sus entries.
///
/// Convención de signo (clave): **amount POSITIVO aumenta lo adeudado, NEGATIVO
/// lo reduce (abono)**, sin importar la dirección de la deuda. El `type` de la
/// deuda decide el encabezado/color en la UI; el signo del entry decide el saldo.
class InformalDebtEntries extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// FK a la deuda. cascade: borrar la deuda borra sus movimientos (un
  /// movimiento de deuda no tiene sentido huérfano).
  IntColumn get debtId =>
      integer().references(InformalDebts, #id, onDelete: KeyAction.cascade)();

  /// Pesos enteros (Money). + aumenta deuda, − es abono.
  IntColumn get amount => integer()();

  /// Fecha del movimiento (para el cálculo de interés del gota a gota por días).
  DateTimeColumn get date => dateTime()();

  TextColumn get note => text().nullable()();

  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}
