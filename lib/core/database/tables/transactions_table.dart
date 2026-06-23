import 'package:drift/drift.dart';

import 'accounts_table.dart';
import 'categories_table.dart';

/// Tipo de movimiento: gasto, ingreso o transferencia entre cuentas.
///
/// Una **transferencia** mueve dinero de una cuenta a otra (`accountId` →
/// `toAccountId`) SIN ser ingreso ni gasto: no infla el flujo del mes ni los
/// reportes/presupuestos. Cubre el retiro de efectivo (Banco→Efectivo) y el pago
/// de tarjeta de crédito (Banco→Tarjeta, que reduce la deuda).
enum TransactionType { expense, income, transfer }

/// Movimientos de dinero (ingresos, gastos y transferencias). Cada uno pertenece
/// a una cuenta y, opcionalmente, a una categoría.
///
/// El `amount` se guarda SIEMPRE positivo (en pesos enteros); el `type` define
/// si suma o resta al saldo de la cuenta. Ese ajuste de saldo se hace de forma
/// **atómica** en el repositorio (ver TransactionRepository).
class Transactions extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get type => textEnum<TransactionType>()();

  /// Monto en pesos colombianos enteros, siempre positivo.
  IntColumn get amount => integer()();

  /// Cuenta afectada. En una transferencia es la cuenta **origen** (la que pierde
  /// el dinero); el destino va en [toAccountId]. El `@ReferenceName` desambigua la
  /// doble referencia a Accounts (origen vs. destino) en el manager API de Drift.
  @ReferenceName('transactions')
  IntColumn get accountId => integer().references(Accounts, #id)();

  /// Cuenta **destino** de una transferencia (la que recibe). Nula para
  /// ingresos/gastos. `SetNull` al borrar la cuenta destino: el movimiento no
  /// queda huérfano y conserva su origen.
  @ReferenceName('incomingTransfers')
  IntColumn get toAccountId => integer()
      .nullable()
      .references(Accounts, #id, onDelete: KeyAction.setNull)();

  IntColumn get categoryId =>
      integer().nullable().references(Categories, #id)();

  /// Fecha del movimiento (la que importa para reportes/presupuestos).
  DateTimeColumn get date => dateTime()();

  /// Nombre de a quién se le pagó cuando es un pago a un **tercero** (no a una
  /// cuenta propia). Decora un `expense`; el dinero se mueve como gasto normal,
  /// NO como transferencia (así no queda invisible en reportes). Nullable.
  TextColumn get recipientName => text().nullable()();

  TextColumn get note => text().nullable()();

  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}
