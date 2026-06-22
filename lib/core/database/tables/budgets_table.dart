import 'package:drift/drift.dart';

import 'categories_table.dart';

/// Presupuesto mensual por categoría.
///
/// Modelo "una fila = (categoría, año, mes)". El **"reset mensual" no borra
/// nada**: cada mes es su propia fila y un mes sin fila significa simplemente
/// "sin presupuesto" para esa categoría. Así el historial de cada mes queda
/// intacto y auditable, igual que las transacciones, y "empezar limpio" en un
/// mes nuevo es solo apuntar a otra terna (year, month) donde aún no hay filas.
///
/// La **clave primaria es compuesta (categoryId, year, month)**: "el presupuesto
/// de Mercado para junio 2026" es único por definición, así que delegamos en
/// SQLite la garantía de que no haya duplicados —sin un índice único aparte— y
/// coincide con cómo siempre se consulta (por categoría y mes). Mismo patrón que
/// `FinancialParameters`.
class Budgets extends Table {
  /// Categoría presupuestada. FK a Categories. Sin `onDelete: cascade` a
  /// propósito: en Guaca las categorías se archivan, no se borran, y el
  /// presupuesto de un mes cerrado es histórico y debe sobrevivir.
  IntColumn get categoryId => integer().references(Categories, #id)();

  /// Año del presupuesto (p. ej. 2026).
  IntColumn get year => integer()();

  /// Mes del presupuesto, 1–12 (validado en la capa de aplicación).
  IntColumn get month => integer()();

  /// Límite mensual en pesos colombianos enteros (clase Money). Siempre > 0:
  /// "presupuesto de 0" no existe; eso es "sin presupuesto" = sin fila.
  IntColumn get monthlyLimit => integer()();

  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();

  /// Identidad = (categoría, año, mes).
  @override
  Set<Column> get primaryKey => {categoryId, year, month};
}
