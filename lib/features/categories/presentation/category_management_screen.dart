import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/categories_table.dart';
import 'package:guaca/core/widgets/friendly_error_view.dart';
import 'package:guaca/features/categories/presentation/category_providers.dart';
import 'package:guaca/features/categories/presentation/widgets/category_avatar.dart';
import 'package:guaca/features/categories/presentation/widgets/category_form_sheet.dart';

/// Pantalla de gestión de categorías: crear, editar, archivar/restaurar y
/// reordenar, separadas por Gastos / Ingresos. Antes no se podían gestionar.
class CategoryManagementScreen extends StatelessWidget {
  const CategoryManagementScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => const CategoryManagementScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Categorías'),
          bottom: const TabBar(
            tabs: [Tab(text: 'Gastos'), Tab(text: 'Ingresos')],
          ),
        ),
        body: const TabBarView(
          children: [
            _CategoryList(kind: CategoryKind.expense),
            _CategoryList(kind: CategoryKind.income),
          ],
        ),
      ),
    );
  }
}

class _CategoryList extends ConsumerWidget {
  final CategoryKind kind;
  const _CategoryList({required this.kind});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categoriesAsync = ref.watch(categoriesByKindProvider(kind));

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'categoryFab', // único: se abre con push sobre el HomeShell
        onPressed: () => CategoryFormSheet.show(context, kind: kind),
        icon: const Icon(Icons.add),
        label: const Text('Categoría'),
      ),
      body: categoriesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => const FriendlyErrorView(),
        data: (categories) {
          final active = categories.where((c) => !c.archived).toList();
          final archived = categories.where((c) => c.archived).toList();
          return ListView(
            padding: const EdgeInsets.only(bottom: 96),
            children: [
              ReorderableListView(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: true,
                onReorder: (oldIndex, newIndex) async {
                  final ids = [for (final c in active) c.id];
                  if (newIndex > oldIndex) newIndex -= 1;
                  final id = ids.removeAt(oldIndex);
                  ids.insert(newIndex, id);
                  // await: serializa la escritura para no solapar dos arrastres
                  // rápidos y persistir un orden intermedio (N30).
                  await ref.read(categoryRepositoryProvider).reorder(ids);
                },
                children: [
                  for (final c in active)
                    _CategoryTile(
                      key: ValueKey(c.id),
                      category: c,
                      kind: kind,
                      reorderable: true,
                    ),
                ],
              ),
              if (archived.isNotEmpty) ...[
                const Padding(
                  padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Text('Archivadas'),
                ),
                for (final c in archived)
                  _CategoryTile(
                    key: ValueKey(c.id),
                    category: c,
                    kind: kind,
                    reorderable: false,
                  ),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _CategoryTile extends ConsumerWidget {
  final Category category;
  final CategoryKind kind;
  final bool reorderable;
  const _CategoryTile({
    super.key,
    required this.category,
    required this.kind,
    required this.reorderable,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(categoryRepositoryProvider);
    return ListTile(
      leading: CategoryAvatar(
        colorArgb: category.color,
        iconKey: category.icon,
      ),
      title: Text(category.name),
      subtitle: category.archived ? const Text('Archivada') : null,
      onTap: category.archived
          ? null
          : () => CategoryFormSheet.show(context, kind: kind, category: category),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (category.archived)
            TextButton(
              onPressed: () => repo.unarchiveCategory(category.id),
              child: const Text('Restaurar'),
            )
          else
            IconButton(
              tooltip: 'Archivar',
              icon: const Icon(Icons.archive_outlined),
              onPressed: () => repo.archiveCategory(category.id),
            ),
          if (reorderable)
            const Padding(
              padding: EdgeInsets.only(left: 4),
              child: Icon(Icons.drag_handle),
            ),
        ],
      ),
    );
  }
}
