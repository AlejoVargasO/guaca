import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/database_provider.dart';
import 'package:guaca/core/database/tables/categories_table.dart';
import 'package:guaca/features/categories/data/category_repository.dart';

final categoryRepositoryProvider = Provider<CategoryRepository>((ref) {
  return CategoryRepository(ref.watch(databaseProvider));
});

/// Categorías de gasto (para el selector al registrar un gasto).
final expenseCategoriesProvider = StreamProvider<List<Category>>((ref) {
  return ref.watch(categoryRepositoryProvider).watchByKind(CategoryKind.expense);
});

/// Categorías de ingreso.
final incomeCategoriesProvider = StreamProvider<List<Category>>((ref) {
  return ref.watch(categoryRepositoryProvider).watchByKind(CategoryKind.income);
});

/// Todas las categorías activas.
final allCategoriesProvider = StreamProvider<List<Category>>((ref) {
  return ref.watch(categoryRepositoryProvider).watchAll();
});

/// Categorías de un tipo incluidas las archivadas (pantalla de gestión).
final categoriesByKindProvider =
    StreamProvider.family<List<Category>, CategoryKind>((ref, kind) {
  return ref.watch(categoryRepositoryProvider).watchAllByKind(kind);
});

/// Mapa id → categoría, para resolver rápido la categoría de un movimiento.
final categoriesByIdProvider = Provider<Map<int, Category>>((ref) {
  final categories = ref.watch(allCategoriesProvider).value ?? const <Category>[];
  return {for (final c in categories) c.id: c};
});
