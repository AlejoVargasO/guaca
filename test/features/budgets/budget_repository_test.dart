import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/categories_table.dart';
import 'package:guaca/features/budgets/data/budget_repository.dart';

void main() {
  late AppDatabase db;
  late BudgetRepository repo;
  late int mercadoId;

  Future<int> newCategory(String name, String icon) {
    return db.into(db.categories).insert(
          CategoriesCompanion.insert(
            name: name,
            kind: CategoryKind.expense,
            icon: icon,
            color: 0xFF000000,
          ),
        );
  }

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = BudgetRepository(db);
    mercadoId = await newCategory('Mercado', 'mercado');
  });

  tearDown(() => db.close());

  test('setBudget crea y luego actualiza el límite (upsert, no duplica)',
      () async {
    await repo.setBudget(
        categoryId: mercadoId, year: 2026, month: 6, monthlyLimit: 400000);
    var budgets = await repo.watchMonthBudgets(2026, 6).first;
    expect(budgets.length, 1);
    expect(budgets.first.budget.monthlyLimit, 400000);
    expect(budgets.first.category?.name, 'Mercado');

    await repo.setBudget(
        categoryId: mercadoId, year: 2026, month: 6, monthlyLimit: 500000);
    budgets = await repo.watchMonthBudgets(2026, 6).first;
    expect(budgets.length, 1);
    expect(budgets.first.budget.monthlyLimit, 500000);
  });

  test('el presupuesto es por mes: junio no contamina mayo', () async {
    await repo.setBudget(
        categoryId: mercadoId, year: 2026, month: 5, monthlyLimit: 300000);
    await repo.setBudget(
        categoryId: mercadoId, year: 2026, month: 6, monthlyLimit: 400000);

    expect((await repo.watchMonthBudgets(2026, 5).first).first.budget.monthlyLimit,
        300000);
    expect((await repo.watchMonthBudgets(2026, 6).first).first.budget.monthlyLimit,
        400000);
    expect(await repo.watchMonthBudgets(2026, 7).first, isEmpty);
  });

  test('removeBudget vuelve a "sin presupuesto"', () async {
    await repo.setBudget(
        categoryId: mercadoId, year: 2026, month: 6, monthlyLimit: 400000);
    await repo.removeBudget(categoryId: mercadoId, year: 2026, month: 6);
    expect(await repo.watchMonthBudgets(2026, 6).first, isEmpty);
  });

  test('copyFromPreviousMonth copia los faltantes sin pisar lo ya fijado',
      () async {
    final transporteId = await newCategory('Transporte', 'transporte');
    // Mayo: dos presupuestos.
    await repo.setBudget(
        categoryId: mercadoId, year: 2026, month: 5, monthlyLimit: 400000);
    await repo.setBudget(
        categoryId: transporteId, year: 2026, month: 5, monthlyLimit: 100000);
    // Junio: ya existe uno para Mercado con otro límite (no debe pisarse).
    await repo.setBudget(
        categoryId: mercadoId, year: 2026, month: 6, monthlyLimit: 999000);

    final copied = await repo.copyFromPreviousMonth(year: 2026, month: 6);
    expect(copied, 1); // solo Transporte; Mercado ya existía en junio

    final june = await repo.watchMonthBudgets(2026, 6).first;
    expect(june.length, 2);
    final byCat = {
      for (final v in june) v.budget.categoryId: v.budget.monthlyLimit
    };
    expect(byCat[mercadoId], 999000); // intacto
    expect(byCat[transporteId], 100000); // copiado de mayo
  });

  test('copyFromPreviousMonth NO revive presupuestos de categorías archivadas',
      () async {
    final antojosId = await newCategory('Antojos', 'otros');
    await repo.setBudget(
        categoryId: mercadoId, year: 2026, month: 5, monthlyLimit: 400000);
    await repo.setBudget(
        categoryId: antojosId, year: 2026, month: 5, monthlyLimit: 50000);

    // Archivar 'Antojos' después de presupuestarla en mayo.
    await (db.update(db.categories)..where((c) => c.id.equals(antojosId)))
        .write(const CategoriesCompanion(archived: Value(true)));

    final copied = await repo.copyFromPreviousMonth(year: 2026, month: 6);
    expect(copied, 1); // solo Mercado; Antojos archivada se omite

    final june = await repo.watchMonthBudgets(2026, 6).first;
    final cats = june.map((v) => v.budget.categoryId).toSet();
    expect(cats.contains(mercadoId), isTrue);
    expect(cats.contains(antojosId), isFalse);
  });
}
