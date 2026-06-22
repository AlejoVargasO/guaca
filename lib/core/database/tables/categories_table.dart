import 'package:drift/drift.dart';

/// Naturaleza de la categoría: para gastos o para ingresos.
enum CategoryKind { expense, income }

/// Categorías para clasificar las transacciones. Vienen unas por defecto
/// (sembradas), pero el usuario puede crear las suyas.
class Categories extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get name => text().withLength(min: 1, max: 40)();

  /// Si la categoría es de gasto o de ingreso.
  TextColumn get kind => textEnum<CategoryKind>()();

  /// Clave del ícono (se mapea a un IconData const en la capa de presentación;
  /// guardar la clave —y no el codepoint— mantiene el tree-shaking de íconos).
  TextColumn get icon => text()();

  /// Color de la categoría como valor ARGB entero.
  IntColumn get color => integer()();

  /// Marca las categorías sembradas por defecto.
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();

  /// Categoría archivada: se oculta sin borrar su historial.
  BoolColumn get archived => boolean().withDefault(const Constant(false))();

  /// Orden de aparición en las listas.
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}
