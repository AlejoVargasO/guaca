import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/categories_table.dart';
import 'package:guaca/features/categories/data/category_repository.dart';

void main() {
  late AppDatabase db;
  late CategoryRepository repo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = CategoryRepository(db);
  });
  tearDown(() => db.close());

  test('crear, editar y archivar/restaurar una categoría', () async {
    final id = await repo.createCategory(
      name: 'Mascotas',
      kind: CategoryKind.expense,
      icon: 'mascotas',
      color: 0xFF388E3C,
    );
    expect((await repo.watchByKind(CategoryKind.expense).first)
        .any((c) => c.id == id), isTrue);

    await repo.updateCategory(
        id: id, name: 'Mis mascotas', icon: 'mascotas', color: 0xFFD32F2F);
    var c = (await repo.watchAllByKind(CategoryKind.expense).first)
        .firstWhere((c) => c.id == id);
    expect(c.name, 'Mis mascotas');
    expect(c.color, 0xFFD32F2F);

    await repo.archiveCategory(id);
    expect((await repo.watchByKind(CategoryKind.expense).first)
        .any((c) => c.id == id), isFalse);

    await repo.unarchiveCategory(id);
    expect((await repo.watchByKind(CategoryKind.expense).first)
        .any((c) => c.id == id), isTrue);
  });

  test('guarda el cubo al crear y permite quitarlo (bucket → null) al editar',
      () async {
    final id = await repo.createCategory(
      name: 'Ahorro programado',
      kind: CategoryKind.expense,
      icon: 'otros',
      color: 0xFF388E3C,
      bucket: CategoryBucket.save,
    );

    Future<CategoryBucket?> readBucket() async =>
        (await repo.watchAllByKind(CategoryKind.expense).first)
            .firstWhere((c) => c.id == id)
            .bucket;

    expect(await readBucket(), CategoryBucket.save);

    // Editar SIN pasar bucket lo deja en null (es opcional): el invariante clave
    // es que se pueda QUITAR la clasificación, no que se preserve sola.
    await repo.updateCategory(
        id: id, name: 'Ahorro programado', icon: 'otros', color: 0xFF388E3C);
    expect(await readBucket(), isNull);

    // Y se puede reasignar.
    await repo.updateCategory(
      id: id,
      name: 'Ahorro programado',
      icon: 'otros',
      color: 0xFF388E3C,
      bucket: CategoryBucket.need,
    );
    expect(await readBucket(), CategoryBucket.need);
  });

  test('reorder asigna sortOrder según el orden dado', () async {
    // Hay categorías sembradas por defecto; reordenamos la lista COMPLETA del
    // tipo (igual que la pantalla de gestión) poniendo c, a, b al frente.
    final a = await repo.createCategory(
        name: 'A', kind: CategoryKind.income, icon: 'otros', color: 1);
    final b = await repo.createCategory(
        name: 'B', kind: CategoryKind.income, icon: 'otros', color: 1);
    final c = await repo.createCategory(
        name: 'C', kind: CategoryKind.income, icon: 'otros', color: 1);

    final ids = (await repo.watchByKind(CategoryKind.income).first)
        .map((e) => e.id)
        .toList()
      ..removeWhere((id) => id == a || id == b || id == c);
    await repo.reorder([c, a, b, ...ids]);

    final ordered = await repo.watchByKind(CategoryKind.income).first;
    expect(ordered.take(3).map((e) => e.id).toList(), [c, a, b]);
  });

  test('rechaza nombre vacío o de solo espacios (N28)', () async {
    expect(
      () => repo.createCategory(
          name: '   ', kind: CategoryKind.expense, icon: 'otros', color: 1),
      throwsArgumentError,
    );
    final id = await repo.createCategory(
        name: 'Real', kind: CategoryKind.expense, icon: 'otros', color: 1);
    expect(
      () => repo.updateCategory(id: id, name: '  ', icon: 'otros', color: 1),
      throwsArgumentError,
    );
  });

  test('restaurar reubica al final de las activas sin colisión de orden (N13)',
      () async {
    final a = await repo.createCategory(
        name: 'A', kind: CategoryKind.income, icon: 'otros', color: 1);
    final b = await repo.createCategory(
        name: 'B', kind: CategoryKind.income, icon: 'otros', color: 1);
    await repo.createCategory(
        name: 'C', kind: CategoryKind.income, icon: 'otros', color: 1);

    // Archivar A, reordenar las activas (reasigna 0..n-1), restaurar A.
    await repo.archiveCategory(a);
    final actives = (await repo.watchByKind(CategoryKind.income).first)
        .map((e) => e.id)
        .toList();
    await repo.reorder(actives); // 0..n-1 a las activas (sin A)
    await repo.unarchiveCategory(a);

    // A reaparece y su sortOrder es estrictamente mayor que el de toda activa
    // previa: queda al final, sin empatar con ninguna (B sigue antes).
    final all = await repo.watchByKind(CategoryKind.income).first;
    final orders = {for (final c in all) c.id: c.sortOrder};
    expect(orders[a], greaterThan(orders[b]!));
    // No hay dos categorías activas con el mismo sortOrder.
    final orderValues = all.map((c) => c.sortOrder).toList();
    expect(orderValues.toSet().length, orderValues.length);
    // A queda de última en el orden visible.
    expect(all.last.id, a);
  });
}
