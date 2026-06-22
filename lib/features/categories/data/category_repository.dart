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
}
