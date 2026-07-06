import 'package:drift/drift.dart';

import 'accounts_table.dart';
import 'categories_table.dart';
import 'credits_table.dart';
import 'installment_purchases_table.dart';

/// Tipo de movimiento: gasto, ingreso o transferencia entre cuentas.
///
/// Una **transferencia** mueve dinero de una cuenta a otra (`accountId` →
/// `toAccountId`) SIN ser ingreso ni gasto: no infla el flujo del mes ni los
/// reportes/presupuestos. Cubre el retiro de efectivo (Banco→Efectivo) y el pago
/// de una tarjeta de crédito (Banco→Tarjeta-`Credit`, que reduce la deuda).
enum TransactionType { expense, income, transfer }

/// Movimientos de dinero (ingresos, gastos y transferencias). Cada uno tiene un
/// "lado" que puede ser una **cuenta** ([accountId]) o una **tarjeta de
/// crédito** ([creditId]), y, opcionalmente, una categoría.
///
/// El `amount` se guarda SIEMPRE positivo (en pesos enteros); el `type` define
/// si suma o resta al saldo/deuda afectado. Ese ajuste se hace de forma
/// **atómica** en el repositorio (ver TransactionRepository).
///
/// **Formas válidas** (la unificación N36/N37 hizo que la tarjeta viva solo como
/// `Credit`, una deuda con cupo; las invariantes las valida el repo/dominio,
/// Drift no hace CHECK por tipo):
///   - Ingreso/gasto desde **cuenta**: `accountId` (sin `creditId`).
///   - **Gasto con tarjeta**: `creditId` (sin `accountId`) → sube la deuda de la
///     tarjeta y cuenta como gasto con su categoría (presupuestos, cubos…).
///   - Transferencia propia: `accountId` → `toAccountId`.
///   - **Pago de tarjeta**: `accountId` → `toCreditId` → baja el banco y baja la
///     deuda de la tarjeta, sin inflar el flujo del mes.
class Transactions extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get type => textEnum<TransactionType>()();

  /// Monto en pesos colombianos enteros, siempre positivo.
  IntColumn get amount => integer()();

  /// Cuenta afectada. En una transferencia es la cuenta **origen** (la que pierde
  /// el dinero); el destino va en [toAccountId]. **Nullable** desde la
  /// unificación N36/N37: un *gasto con tarjeta* no tiene cuenta (su lado es
  /// [creditId]). El `@ReferenceName` desambigua la doble referencia a Accounts
  /// (origen vs. destino) en el manager API de Drift.
  @ReferenceName('transactions')
  IntColumn get accountId => integer().nullable().references(Accounts, #id)();

  /// Cuenta **destino** de una transferencia (la que recibe). Nula para
  /// ingresos/gastos. `SetNull` al borrar la cuenta destino: el movimiento no
  /// queda huérfano y conserva su origen.
  @ReferenceName('incomingTransfers')
  IntColumn get toAccountId => integer().nullable().references(
    Accounts,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// Tarjeta de crédito que **carga** el movimiento (su lado, en vez de una
  /// cuenta): un *gasto con tarjeta* sube su deuda. Nula salvo en ese caso. Sin
  /// `onDelete` (RESTRICT): una tarjeta con movimientos **no se borra**, se
  /// archiva (`isPaid`); borrarla dejaría gastos huérfanos sin cuenta ni tarjeta,
  /// rompiendo la invariante de que ingreso/gasto tiene exactamente un lado.
  @ReferenceName('cardCharges')
  IntColumn get creditId => integer().nullable().references(Credits, #id)();

  /// Tarjeta de crédito **destino** de un pago (`accountId` → `toCreditId`): baja
  /// la deuda de la tarjeta. Nula salvo en un pago de tarjeta. `SetNull` al borrar
  /// la tarjeta: el abono conserva la cuenta de origen (igual que [toAccountId]).
  @ReferenceName('incomingCreditPayments')
  IntColumn get toCreditId => integer().nullable().references(
    Credits,
    #id,
    onDelete: KeyAction.setNull,
  )();

  IntColumn get categoryId =>
      integer().nullable().references(Categories, #id)();

  /// Cuando este `expense` es la **cuota de una compra a cuotas** (N36/N37 Etapa
  /// 3): además de bajar el banco (lado `accountId`) y contar como gasto con su
  /// categoría, **avanza el plan** (`installmentsPaid`), bajando su pendiente. Es
  /// una etiqueta **ortogonal** al lado: la cuota tiene `accountId` (cuenta) y
  /// `creditId` NULL, así que cumple la invariante de "exactamente un lado". Nula
  /// salvo en una cuota. `SetNull` al borrar el plan: la cuota queda como un gasto
  /// categorizado normal (se conserva el historial), igual que [toCreditId].
  @ReferenceName('installmentPayments')
  IntColumn get installmentPurchaseId => integer().nullable().references(
    InstallmentPurchases,
    #id,
    onDelete: KeyAction.setNull,
  )();

  /// Fecha del movimiento (la que importa para reportes/presupuestos).
  DateTimeColumn get date => dateTime()();

  /// Nombre de a quién se le pagó cuando es un pago a un **tercero** (no a una
  /// cuenta propia). Decora un `expense`; el dinero se mueve como gasto normal,
  /// NO como transferencia (así no queda invisible en reportes). Nullable.
  TextColumn get recipientName => text().nullable()();

  TextColumn get note => text().nullable()();

  /// Medio/canal del movimiento (Bre-B, PSE, débito, efectivo…). Informativo. Nullable.
  TextColumn get medio => text().nullable()();

  /// Si este movimiento es un **costo ligado** a otro (el 4×1000 o una comisión de
  /// una transferencia/retiro): apunta al movimiento padre. El repo borra los
  /// costos junto con el padre (cascada explícita); `SetNull` es la red de
  /// seguridad si un costo sobrevive al padre. Nula en un movimiento normal.
  @ReferenceName('linkedCosts')
  IntColumn get linkedTransactionId => integer().nullable().references(
    Transactions,
    #id,
    onDelete: KeyAction.setNull,
  )();

  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}
