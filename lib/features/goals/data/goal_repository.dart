import 'package:drift/drift.dart';
import 'package:guaca/core/database/app_database.dart';

/// Acceso a datos de las metas de ahorro ([Goals]).
class GoalRepository {
  final AppDatabase _db;

  GoalRepository(this._db);

  /// Metas activas, en su orden (desempata por id para un orden estable).
  Stream<List<Goal>> watchActiveGoals() {
    return (_db.select(_db.goals)
          ..where((g) => g.archived.equals(false))
          ..orderBy([
            (g) => OrderingTerm.asc(g.sortOrder),
            (g) => OrderingTerm.asc(g.id),
          ]))
        .watch();
  }

  /// Crea una meta al final de la lista. Valida nombre no vacío y monto > 0.
  Future<int> createGoal({
    required String name,
    required int targetAmount,
    DateTime? deadline,
    int? accountId,
  }) async {
    final clean = name.trim();
    if (clean.isEmpty) {
      throw ArgumentError.value(name, 'name', 'El nombre no puede estar vacío');
    }
    if (targetAmount <= 0) {
      throw ArgumentError.value(
          targetAmount, 'targetAmount', 'La meta debe ser mayor que 0');
    }
    final maxOrder = await (_db.selectOnly(_db.goals)
          ..addColumns([_db.goals.sortOrder.max()])
          ..where(_db.goals.archived.equals(false)))
        .map((row) => row.read(_db.goals.sortOrder.max()))
        .getSingleOrNull();
    return _db.into(_db.goals).insert(
          GoalsCompanion.insert(
            name: clean,
            targetAmount: targetAmount,
            deadline: Value(deadline),
            accountId: Value(accountId),
            sortOrder: Value((maxOrder ?? -1) + 1),
          ),
        );
  }

  /// Edita una meta. `deadline` y `accountId` se escriben siempre (incluso a
  /// null) para poder **quitar** la fecha o desligar la cuenta.
  Future<void> updateGoal({
    required int id,
    required String name,
    required int targetAmount,
    DateTime? deadline,
    int? accountId,
  }) {
    final clean = name.trim();
    if (clean.isEmpty) {
      throw ArgumentError.value(name, 'name', 'El nombre no puede estar vacío');
    }
    if (targetAmount <= 0) {
      throw ArgumentError.value(
          targetAmount, 'targetAmount', 'La meta debe ser mayor que 0');
    }
    return (_db.update(_db.goals)..where((g) => g.id.equals(id))).write(
      GoalsCompanion(
        name: Value(clean),
        targetAmount: Value(targetAmount),
        deadline: Value(deadline),
        accountId: Value(accountId),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Borra una meta (no la referencia ninguna otra tabla; es seguro borrarla).
  Future<void> deleteGoal(int id) {
    return (_db.delete(_db.goals)..where((g) => g.id.equals(id))).go();
  }
}
