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
}
