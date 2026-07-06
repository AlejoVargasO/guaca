import 'package:drift/drift.dart';

import 'accounts_table.dart';
import 'categories_table.dart';
import 'credits_table.dart';
import 'transactions_table.dart';

/// Cada cuánto se repite una regla. Guardado como texto (`textEnum`): si más
/// adelante agregamos una frecuencia (p. ej. bimestral), el orden de los demás
/// no se corre y los datos existentes no se rompen.
///
/// - `mensual`  → mismo `dayOfMonth` cada mes (con tope al último día del mes).
/// - `quincenal`→ cada 14 días desde el último vencimiento.
/// - `semanal`  → cada 7 días.
/// - `anual`    → cada año en la misma fecha que `startDate`.
enum RecurringFrequency { semanal, quincenal, mensual, anual }

/// Reglas de movimientos que se repiten en el tiempo (arriendo, nómina,
/// servicios, suscripciones…). Es el **cimiento** del roadmap v2: un proveedor
/// diario detecta las vencidas (`nextDueDate <= hoy`) y, según `autoRegister`,
/// crea la [Transactions] correspondiente (modo auto) o solo recuerda
/// ("¿ya pagaste?") para que el usuario la confirme de un toque.
///
/// Reúsa el enum [TransactionType] de [Transactions]: una regla se materializa
/// 1:1 como un movimiento del mismo tipo. En esta primera versión solo se
/// exponen `expense` e `income` (las transferencias recurrentes se difieren).
class RecurringRules extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Nombre que le da el usuario: "Arriendo", "Netflix", "Nómina".
  TextColumn get name => text().withLength(min: 1, max: 60)();

  /// Tipo del movimiento que generará (gasto o ingreso). Texto, como en
  /// [Transactions]. `transfer` no se usa en esta versión.
  TextColumn get type => textEnum<TransactionType>()();

  /// Monto en pesos colombianos enteros, siempre positivo (igual que en
  /// [Transactions]); el `type` define si suma o resta.
  IntColumn get amount => integer()();

  /// Categoría del movimiento. Nullable: los ingresos pueden no llevar categoría.
  IntColumn get categoryId =>
      integer().nullable().references(Categories, #id)();

  /// Cuenta afectada por el movimiento generado. Nullable desde v18: un GASTO
  /// recurrente puede cobrarse a una tarjeta ([creditId]) — servicios y
  /// suscripciones con cargo automático a la tarjeta (hallazgo del 1er
  /// tester). Invariante de dominio: exactamente UNO de accountId/creditId.
  IntColumn get accountId => integer().nullable().references(Accounts, #id)();

  /// Tarjeta de crédito a la que se cobra el gasto generado (sube su deuda,
  /// como cualquier gasto con tarjeta). Solo aplica a `type = expense`; los
  /// ingresos recurrentes siempre van a una cuenta.
  IntColumn get creditId => integer().nullable().references(Credits, #id)();

  /// Cada cuánto se repite.
  TextColumn get frequency => textEnum<RecurringFrequency>()();

  /// Día del mes (1–31) para la frecuencia `mensual`. Se topa al último día del
  /// mes al calcular el vencimiento (día 31 en febrero → 28/29). Nullable: las
  /// frecuencias semanal/quincenal/anual se anclan a [startDate].
  IntColumn get dayOfMonth => integer().nullable()();

  /// Primer vencimiento / ancla de la recurrencia.
  DateTimeColumn get startDate => dateTime()();

  /// Fecha límite opcional: pasada esta fecha la regla se desactiva sola.
  DateTimeColumn get endDate => dateTime().nullable()();

  /// Si está activa (se evalúa en el proveedor diario y se agenda recordatorio).
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();

  /// `true` = registra el movimiento automáticamente al vencer; `false` (default)
  /// = solo recuerda y el usuario confirma de un toque. Elegir por regla.
  BoolColumn get autoRegister => boolean().withDefault(const Constant(false))();

  /// Última vez que se materializó/ejecutó (null si nunca).
  DateTimeColumn get lastExecutedDate => dateTime().nullable()();

  /// Próximo vencimiento. NOT NULL: es el campo que indexa el proveedor diario
  /// (`nextDueDate <= hoy`) y por el que se agenda el recordatorio. Se calcula al
  /// crear la regla y avanza con cada ejecución.
  DateTimeColumn get nextDueDate => dateTime()();

  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}
