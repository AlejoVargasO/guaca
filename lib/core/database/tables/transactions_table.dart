import 'package:drift/drift.dart';

import 'accounts_table.dart';
import 'categories_table.dart';

/// Tipo de movimiento: gasto o ingreso.
enum TransactionType { expense, income }

/// Movimientos de dinero (ingresos y gastos). Cada uno pertenece a una cuenta y,
/// opcionalmente, a una categoría.
///
/// El `amount` se guarda SIEMPRE positivo (en pesos enteros); el `type` define
/// si suma o resta al saldo de la cuenta. Ese ajuste de saldo se hace de forma
/// **atómica** en el repositorio (ver TransactionRepository).
class Transactions extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get type => textEnum<TransactionType>()();

  /// Monto en pesos colombianos enteros, siempre positivo.
  IntColumn get amount => integer()();

  IntColumn get accountId => integer().references(Accounts, #id)();

  IntColumn get categoryId =>
      integer().nullable().references(Categories, #id)();

  /// Fecha del movimiento (la que importa para reportes/presupuestos).
  DateTimeColumn get date => dateTime()();

  TextColumn get note => text().nullable()();

  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}
