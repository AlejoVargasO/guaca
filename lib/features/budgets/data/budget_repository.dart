import 'package:drift/drift.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/budgets/data/budget_view.dart';

/// Acceso a datos de presupuestos mensuales por categoría.
///
/// El "reset mensual" es estructural: nunca borramos filas; cada mes vive en su
/// propia terna (categoryId, year, month). Un mes sin fila = sin presupuesto.
/// El gasto real NO se guarda aquí: se deriva de las transacciones del mes (ver
/// `spentByCategoryProvider`), así el semáforo siempre cuadra con los
/// movimientos y reacciona a cualquier cambio.
class BudgetRepository {
  final AppDatabase _db;

  BudgetRepository(this._db);

  /// Presupuestos de un mes con su categoría (left join para que un presupuesto
  /// de una categoría archivada se siga viendo). Ordenados por el orden de la
  /// categoría. Reactivo.
  Stream<List<BudgetView>> watchMonthBudgets(int year, int month) {
    final query = _db.select(_db.budgets).join([
      leftOuterJoin(
        _db.categories,
        _db.categories.id.equalsExp(_db.budgets.categoryId),
      ),
    ])
      ..where(_db.budgets.year.equals(year) & _db.budgets.month.equals(month))
      ..orderBy([OrderingTerm.asc(_db.categories.sortOrder)]);
    return query.watch().map(
          (rows) => rows
              .map(
                (row) => BudgetView(
                  budget: row.readTable(_db.budgets),
                  category: row.readTableOrNull(_db.categories),
                ),
              )
              .toList(),
        );
  }

  /// Estado puntual de una categoría en un mes: su límite, lo gastado (suma de
  /// gastos de la categoría en el mes) y su nombre. `null` si no tiene
  /// presupuesto ese mes. Para el aviso de presupuesto tras registrar un gasto.
  Future<({int limit, int spent, String name})?> statusFor(
    int categoryId,
    int year,
    int month,
  ) async {
    final budget = await (_db.select(_db.budgets)
          ..where((b) =>
              b.categoryId.equals(categoryId) &
              b.year.equals(year) &
              b.month.equals(month)))
        .getSingleOrNull();
    if (budget == null) return null;

    final start = DateTime(year, month, 1);
    final end = DateTime(year, month + 1, 1);
    final sumExp = _db.transactions.amount.sum();
    // Une con accounts y EXCLUYE archivadas, igual que watchMonth (la fuente del
    // semáforo en pantalla). Sin esto, el gasto de una cuenta luego archivada
    // contaba aquí pero no en el semáforo → la alerta y la pantalla mostraban
    // cifras distintas para el mismo presupuesto (hallazgo N9).
    final spentRow = await (_db.selectOnly(_db.transactions)
          ..addColumns([sumExp])
          ..join([
            innerJoin(_db.accounts,
                _db.accounts.id.equalsExp(_db.transactions.accountId)),
          ])
          ..where(_db.transactions.categoryId.equals(categoryId) &
              _db.transactions.type.equalsValue(TransactionType.expense) &
              _db.transactions.date.isBiggerOrEqualValue(start) &
              _db.transactions.date.isSmallerThanValue(end) &
              _db.accounts.archived.equals(false)))
        .getSingle();
    final spent = spentRow.read(sumExp) ?? 0;

    final cat = await (_db.select(_db.categories)
          ..where((c) => c.id.equals(categoryId)))
        .getSingleOrNull();

    return (limit: budget.monthlyLimit, spent: spent, name: cat?.name ?? 'categoría');
  }

  /// Fija o actualiza el límite de una categoría para un mes (upsert sobre la
  /// clave primaria compuesta).
  Future<void> setBudget({
    required int categoryId,
    required int year,
    required int month,
    required int monthlyLimit,
  }) {
    return _db.into(_db.budgets).insertOnConflictUpdate(
          BudgetsCompanion.insert(
            categoryId: categoryId,
            year: year,
            month: month,
            monthlyLimit: monthlyLimit,
            updatedAt: Value(DateTime.now()),
          ),
        );
  }

  /// Quita el presupuesto de una categoría en un mes (vuelve a "sin presupuesto").
  Future<void> removeBudget({
    required int categoryId,
    required int year,
    required int month,
  }) {
    return (_db.delete(_db.budgets)
          ..where((b) =>
              b.categoryId.equals(categoryId) &
              b.year.equals(year) &
              b.month.equals(month)))
        .go();
  }

  /// Acción EXPLÍCITA del usuario ("Copiar límites del mes pasado"): copia al mes
  /// destino los límites del mes anterior que aún no existan este mes (no pisa lo
  /// ya fijado). No hay auto-rollover; esto solo corre si el usuario lo pide.
  /// Devuelve cuántos se copiaron.
  Future<int> copyFromPreviousMonth({
    required int year,
    required int month,
  }) {
    final prevYear = month == 1 ? year - 1 : year;
    final prevMonth = month == 1 ? 12 : month - 1;

    return _db.transaction(() async {
      final previous = await (_db.select(_db.budgets)
            ..where((b) => b.year.equals(prevYear) & b.month.equals(prevMonth)))
          .get();
      final current = await (_db.select(_db.budgets)
            ..where((b) => b.year.equals(year) & b.month.equals(month)))
          .get();
      final alreadySet = current.map((b) => b.categoryId).toSet();

      // No revivir presupuestos de categorías archivadas: el usuario las archivó
      // justamente para dejar de gestionarlas (el alta normal tampoco las
      // ofrece). Misma regla "solo categorías activas" en ambos caminos.
      final archived = await (_db.select(_db.categories)
            ..where((c) => c.archived.equals(true)))
          .get();
      final archivedIds = archived.map((c) => c.id).toSet();

      var copied = 0;
      for (final b in previous) {
        if (alreadySet.contains(b.categoryId)) continue;
        if (archivedIds.contains(b.categoryId)) continue;
        await _db.into(_db.budgets).insert(
              BudgetsCompanion.insert(
                categoryId: b.categoryId,
                year: year,
                month: month,
                monthlyLimit: b.monthlyLimit,
              ),
            );
        copied++;
      }
      return copied;
    });
  }
}
