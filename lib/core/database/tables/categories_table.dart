import 'package:drift/drift.dart';

/// Naturaleza de la categoría: para gastos o para ingresos.
enum CategoryKind { expense, income }

/// Cubo del modelo 50/30/20 (o 70/20/10) al que pertenece una categoría de gasto:
/// necesidad, deseo o ahorro. Es **opcional** (nullable): las categorías sin
/// clasificar quedan fuera de los cubos hasta que el usuario las etiquete, y las
/// de ingreso nunca lo usan (el 50/30/20 reparte el gasto contra el ingreso).
enum CategoryBucket { need, want, save }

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

  /// Cubo 50/30/20 (necesidad/deseo/ahorro). Nullable: categorías heredadas o
  /// "Otros" quedan sin clasificar; las de ingreso no lo usan.
  TextColumn get bucket => textEnum<CategoryBucket>().nullable()();

  /// Marca las categorías sembradas por defecto.
  BoolColumn get isDefault => boolean().withDefault(const Constant(false))();

  /// Categoría archivada: se oculta sin borrar su historial.
  BoolColumn get archived => boolean().withDefault(const Constant(false))();

  /// Orden de aparición en las listas.
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}
