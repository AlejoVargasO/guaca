import 'package:drift/drift.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/categories_table.dart';

/// Acceso a datos de las categorías.
class CategoryRepository {
  final AppDatabase _db;

  CategoryRepository(this._db);

  /// Categorías activas de un tipo (gasto o ingreso), en su orden.
  Stream<List<Category>> watchByKind(CategoryKind kind) {
    return (_db.select(_db.categories)
          ..where((c) => c.kind.equalsValue(kind) & c.archived.equals(false))
          ..orderBy([(c) => OrderingTerm.asc(c.sortOrder)]))
        .watch();
  }

  /// Todas las categorías activas (para mapear id → categoría al mostrar).
  Stream<List<Category>> watchAll() {
    return (_db.select(_db.categories)
          ..where((c) => c.archived.equals(false))
          ..orderBy([(c) => OrderingTerm.asc(c.sortOrder)]))
        .watch();
  }

  /// Categorías de un tipo **incluidas las archivadas** (para la pantalla de
  /// gestión, que permite restaurarlas).
  Stream<List<Category>> watchAllByKind(CategoryKind kind) {
    return (_db.select(_db.categories)
          ..where((c) => c.kind.equalsValue(kind))
          ..orderBy([
            (c) => OrderingTerm.asc(c.archived),
            (c) => OrderingTerm.asc(c.sortOrder),
          ]))
        .watch();
  }

  /// Crea una categoría del usuario al final de su lista (último sortOrder + 1).
  Future<int> createCategory({
    required String name,
    required CategoryKind kind,
    required String icon,
    required int color,
  }) async {
    final maxOrder = await (_db.selectOnly(_db.categories)
          ..addColumns([_db.categories.sortOrder.max()])
          ..where(_db.categories.kind.equalsValue(kind)))
        .map((row) => row.read(_db.categories.sortOrder.max()))
        .getSingleOrNull();
    return _db.into(_db.categories).insert(
          CategoriesCompanion.insert(
            name: name,
            kind: kind,
            icon: icon,
            color: color,
            sortOrder: Value((maxOrder ?? -1) + 1),
          ),
        );
  }

  /// Edita nombre, ícono y color de una categoría.
  Future<void> updateCategory({
    required int id,
    required String name,
    required String icon,
    required int color,
  }) {
    return (_db.update(_db.categories)..where((c) => c.id.equals(id))).write(
      CategoriesCompanion(
        name: Value(name),
        icon: Value(icon),
        color: Value(color),
      ),
    );
  }

  Future<void> archiveCategory(int id) {
    return (_db.update(_db.categories)..where((c) => c.id.equals(id)))
        .write(const CategoriesCompanion(archived: Value(true)));
  }

  Future<void> unarchiveCategory(int id) {
    return (_db.update(_db.categories)..where((c) => c.id.equals(id)))
        .write(const CategoriesCompanion(archived: Value(false)));
  }

  /// Reordena las categorías: asigna sortOrder según el orden de [orderedIds].
  Future<void> reorder(List<int> orderedIds) {
    return _db.transaction(() async {
      for (var i = 0; i < orderedIds.length; i++) {
        await (_db.update(_db.categories)..where((c) => c.id.equals(orderedIds[i])))
            .write(CategoriesCompanion(sortOrder: Value(i)));
      }
    });
  }
}
