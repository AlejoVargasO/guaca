import 'package:drift/drift.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/categories_table.dart';

/// Acceso a datos de las categorías.
class CategoryRepository {
  final AppDatabase _db;

  CategoryRepository(this._db);

  /// Categorías activas de un tipo (gasto o ingreso), en su orden. Desempata por
  /// `id` para que dos con el mismo sortOrder tengan un orden estable (N38).
  Stream<List<Category>> watchByKind(CategoryKind kind) {
    return (_db.select(_db.categories)
          ..where((c) => c.kind.equalsValue(kind) & c.archived.equals(false))
          ..orderBy([
            (c) => OrderingTerm.asc(c.sortOrder),
            (c) => OrderingTerm.asc(c.id),
          ]))
        .watch();
  }

  /// Todas las categorías activas (para mapear id → categoría al mostrar).
  Stream<List<Category>> watchAll() {
    return (_db.select(_db.categories)
          ..where((c) => c.archived.equals(false))
          ..orderBy([
            (c) => OrderingTerm.asc(c.sortOrder),
            (c) => OrderingTerm.asc(c.id),
          ]))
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
            (c) => OrderingTerm.asc(c.id),
          ]))
        .watch();
  }

  /// Crea una categoría del usuario al final de su lista (último sortOrder + 1).
  /// El nombre se recorta y no puede quedar vacío (defensa de datos, N28). El
  /// max se calcula solo sobre las ACTIVAS, para no dejar un hueco por una
  /// archivada con sortOrder alto (N13/N38).
  Future<int> createCategory({
    required String name,
    required CategoryKind kind,
    required String icon,
    required int color,
    CategoryBucket? bucket,
  }) async {
    final clean = name.trim();
    if (clean.isEmpty) {
      throw ArgumentError.value(name, 'name', 'El nombre no puede estar vacío');
    }
    final maxOrder = await (_db.selectOnly(_db.categories)
          ..addColumns([_db.categories.sortOrder.max()])
          ..where(_db.categories.kind.equalsValue(kind) &
              _db.categories.archived.equals(false)))
        .map((row) => row.read(_db.categories.sortOrder.max()))
        .getSingleOrNull();
    return _db.into(_db.categories).insert(
          CategoriesCompanion.insert(
            name: clean,
            kind: kind,
            icon: icon,
            color: color,
            bucket: Value(bucket),
            sortOrder: Value((maxOrder ?? -1) + 1),
          ),
        );
  }

  /// Edita nombre, ícono, color y cubo 50/30/20 de una categoría. El nombre se
  /// recorta y no puede quedar vacío (N28). `bucket` se escribe siempre (incluso
  /// a null) para que el usuario pueda **quitar** la clasificación.
  Future<void> updateCategory({
    required int id,
    required String name,
    required String icon,
    required int color,
    CategoryBucket? bucket,
  }) {
    final clean = name.trim();
    if (clean.isEmpty) {
      throw ArgumentError.value(name, 'name', 'El nombre no puede estar vacío');
    }
    return (_db.update(_db.categories)..where((c) => c.id.equals(id))).write(
      CategoriesCompanion(
        name: Value(clean),
        icon: Value(icon),
        color: Value(color),
        bucket: Value(bucket),
      ),
    );
  }

  Future<void> archiveCategory(int id) {
    return (_db.update(_db.categories)..where((c) => c.id.equals(id)))
        .write(const CategoriesCompanion(archived: Value(true)));
  }

  /// Restaura una categoría archivada **al final** de las activas de su tipo
  /// (max activo + 1), para que su sortOrder viejo no choque con una activa y
  /// rompa el orden persistente (N13). Todo en una transacción.
  Future<void> unarchiveCategory(int id) {
    return _db.transaction(() async {
      final cat = await (_db.select(_db.categories)..where((c) => c.id.equals(id)))
          .getSingleOrNull();
      if (cat == null) return;
      final maxOrder = await (_db.selectOnly(_db.categories)
            ..addColumns([_db.categories.sortOrder.max()])
            ..where(_db.categories.kind.equalsValue(cat.kind) &
                _db.categories.archived.equals(false)))
          .map((row) => row.read(_db.categories.sortOrder.max()))
          .getSingleOrNull();
      await (_db.update(_db.categories)..where((c) => c.id.equals(id))).write(
        CategoriesCompanion(
          archived: const Value(false),
          sortOrder: Value((maxOrder ?? -1) + 1),
        ),
      );
    });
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
