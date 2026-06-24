import 'package:drift/drift.dart';

import 'categories_table.dart';
import 'credits_table.dart';

/// **Compra a cuotas** (MSI sin interés o diferida con interés) cargada a una
/// tarjeta de crédito. Es un "mini-préstamo dentro de la tarjeta" (N36/N37 Etapa
/// 3, Modelo C): vive **aparte** del saldo rotativo (`Credit.currentBalance`).
///
/// Efecto en el modelo de dinero:
///  - al comprar: el **cupo** y **"Tu dinero"** bajan por el `principal` (deuda
///    0% en MSI, o con interés); el saldo rotativo de la tarjeta NO se toca.
///  - cada **cuota** es un `expense` categorizado desde una cuenta (baja el banco
///    y cuenta en presupuesto/cubos) que **además** avanza este plan
///    (`installmentsPaid`), bajando su pendiente. Ese doble efecto lo aplica el
///    `TransactionRepository` de forma atómica (ver `installmentPurchaseId` en
///    `Transactions`).
///
/// **MSI vs. con interés** se deriva de `tasaEa == 0` (la app escribe el valor;
/// la comparación exacta a 0.0 es segura). La cuota y el pendiente se CALCULAN
/// con el motor de amortización (no se guardan, para no tener un dato que pueda
/// contradecir el cálculo), igual que la cuota francesa de un préstamo.
class InstallmentPurchases extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Tarjeta que carga la compra. NOT NULL: un plan siempre pertenece a una
  /// tarjeta. Sin `onDelete` (RESTRICT): una tarjeta con planes **no se borra**,
  /// se archiva; borrarla dejaría planes huérfanos. El repo lo valida con un
  /// mensaje claro, y el FK es la red de seguridad.
  @ReferenceName('installmentPurchases')
  IntColumn get creditId => integer().references(Credits, #id)();

  /// Lo que se compró: "Nevera", "Computador".
  TextColumn get description => text().withLength(min: 1, max: 60)();

  /// Categoría de las cuotas, para que cuenten en presupuestos y cubos 50/30/20.
  /// Nullable: el usuario puede dejarla sin clasificar.
  IntColumn get categoryId =>
      integer().nullable().references(Categories, #id)();

  /// Monto TOTAL de la compra, en pesos enteros. Base del calendario de cuotas.
  IntColumn get principal => integer()();

  /// Número total de cuotas (N).
  IntColumn get installments => integer()();

  /// Cuántas cuotas se han pagado (0..installments). Avanza con cada pago de
  /// cuota y se revierte al borrar/editar ese pago. El pendiente se deriva de
  /// aquí con el calendario de amortización.
  IntColumn get installmentsPaid =>
      integer().withDefault(const Constant(0))();

  /// Tasa efectiva ANUAL como fracción (misma convención que Credits). **0 = MSI**
  /// (meses sin intereses); > 0 = compra diferida con interés.
  RealColumn get tasaEa => real().withDefault(const Constant(0))();

  /// Fecha de la compra. Ancla para la previsión de "próxima cuota".
  DateTimeColumn get purchaseDate => dateTime()();

  /// Pagadas las N cuotas → plan saldado (ya no suma al pendiente ni al cupo).
  BoolColumn get isSettled => boolean().withDefault(const Constant(false))();
  DateTimeColumn get settledAt => dateTime().nullable()();

  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}
