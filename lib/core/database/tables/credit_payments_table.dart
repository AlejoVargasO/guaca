import 'package:drift/drift.dart';

import 'credits_table.dart';
import 'transactions_table.dart';

/// Desglose **informativo** de cada pago a un crédito (Oleada 2, slice 4):
/// cuánto del pago fue interés y cuánto capital, más el saldo sobre el que se
/// estimó. Responde "¿cuánto interés pagué este año?" sin cambiar la mecánica
/// del dinero: el saldo del crédito sigue bajando por el monto COMPLETO del
/// pago (el rotativo no acumula interés en `currentBalance`).
///
/// Es un **complemento** del movimiento, no un duplicado: el pago YA es una
/// transacción (`transfer` → `toCreditId`) y esa sigue siendo la verdad del
/// dinero. Aquí solo vive la foto del estimado, tomada en el momento de
/// registrar (como los `NetWorthSnapshots`: guardar el valor real de ese
/// instante, no reconstruirlo después). Los pagos anteriores a la v17 no
/// tienen fila (reconstruir su saldo previo sería inventar) y la UI los
/// muestra "sin desglose".
class CreditPayments extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Crédito que recibió el pago. `cascade` es red de seguridad: en la práctica
  /// un crédito con pagos no se puede borrar (deleteCredit lo bloquea porque
  /// hay movimientos `to_credit_id`), pero si alguna vía lo borrara, su
  /// desglose no tiene sentido sin él.
  IntColumn get creditId =>
      integer().references(Credits, #id, onDelete: KeyAction.cascade)();

  /// El movimiento de pago (transfer → toCreditId) al que pertenece este
  /// desglose, 1:1 (`unique`). `cascade`: si el pago se borra (con reversa
  /// exacta en el repo), la foto se va con él — un desglose sin movimiento
  /// sería un pago fantasma en los totales.
  IntColumn get transactionId => integer().unique().references(
    Transactions,
    #id,
    onDelete: KeyAction.cascade,
  )();

  /// Monto del pago en pesos (copia del movimiento; el repo la recrea al
  /// editar, así que no diverge). Permite sumar totales sin join.
  IntColumn get amount => integer()();

  /// Porción estimada de interés, en pesos: `round(balanceBefore × i_mensual)`,
  /// capeada al monto. El capital NO se guarda: es `amount − interestPortion`
  /// (un dato derivado guardado podría contradecir al cálculo).
  IntColumn get interestPortion => integer()();

  /// Saldo del crédito justo ANTES de aplicar el pago (la base del estimado).
  /// Transparencia: la UI puede explicar de dónde salió el interés.
  IntColumn get balanceBefore => integer()();

  /// Fecha del pago (copia de la fecha del movimiento, recreada al editar).
  /// Denormalizada para que "intereses de este año" sea un filtro directo.
  DateTimeColumn get paidAt => dateTime()();

  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
}
