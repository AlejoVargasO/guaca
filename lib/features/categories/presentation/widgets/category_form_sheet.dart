import 'package:flutter/material.dart';
import 'package:guaca/core/widgets/sheet_insets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/categories_table.dart';
import 'package:guaca/features/categories/presentation/category_icons.dart';
import 'package:guaca/features/categories/presentation/category_providers.dart';
import 'package:guaca/features/reports/domain/bucket_breakdown.dart';

/// Paleta de colores para categorías del usuario (ARGB). Tonos legibles en
/// claro y oscuro.
const List<int> kCategoryColors = [
  0xFF1976D2, 0xFF388E3C, 0xFFD32F2F, 0xFFF57C00,
  0xFF7B1FA2, 0xFF00796B, 0xFFC2185B, 0xFF5D4037,
  0xFF455A64, 0xFF0288D1, 0xFF689F38, 0xFFE64A19,
];

/// Hoja para **crear o editar** una categoría del usuario: nombre, ícono y color.
class CategoryFormSheet extends ConsumerStatefulWidget {
  final CategoryKind kind;
  final Category? category;

  const CategoryFormSheet({super.key, required this.kind, this.category});

  bool get isEditing => category != null;

  static Future<void> show(
    BuildContext context, {
    required CategoryKind kind,
    Category? category,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => CategoryFormSheet(kind: kind, category: category),
    );
  }

  @override
  ConsumerState<CategoryFormSheet> createState() => _CategoryFormSheetState();
}

class _CategoryFormSheetState extends ConsumerState<CategoryFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late String _icon;
  late int _color;
  late CategoryBucket? _bucket;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final c = widget.category;
    _name = TextEditingController(text: c?.name ?? '');
    _icon = c?.icon ?? kCategoryIcons.keys.first;
    _color = c?.color ?? kCategoryColors.first;
    _bucket = c?.bucket;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final repo = ref.read(categoryRepositoryProvider);
    try {
      // El cubo 50/30/20 solo aplica a gastos; en ingresos se guarda null.
      final bucket = widget.kind == CategoryKind.expense ? _bucket : null;
      if (widget.isEditing) {
        await repo.updateCategory(
          id: widget.category!.id,
          name: _name.text.trim(),
          icon: _icon,
          color: _color,
          bucket: bucket,
        );
      } else {
        await repo.createCategory(
          name: _name.text.trim(),
          kind: widget.kind,
          icon: _icon,
          color: _color,
          bucket: bucket,
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('No se pudo guardar la categoría. Inténtalo de nuevo.')),
      );
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = sheetBottomInset(context);
    final iconKeys = kCategoryIcons.keys.toList();

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.isEditing ? 'Editar categoría' : 'Nueva categoría',
                  style: theme.textTheme.titleLarge),
              const SizedBox(height: 16),
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(labelText: 'Nombre'),
                textCapitalization: TextCapitalization.sentences,
                // La columna name de categoría admite máx. 40 (N7).
                inputFormatters: [LengthLimitingTextInputFormatter(40)],
                validator: (v) {
                  final name = (v ?? '').trim();
                  if (name.isEmpty) return 'Ponle un nombre';
                  // No permitir dos categorías activas del mismo tipo con el
                  // mismo nombre (case-insensitive), que confunden el selector y
                  // la leyenda de la torta (N29). Excluye la propia al editar.
                  final existing =
                      ref.read(categoriesByKindProvider(widget.kind)).value ??
                          const <Category>[];
                  final dup = existing.any((c) =>
                      !c.archived &&
                      c.id != widget.category?.id &&
                      c.name.trim().toLowerCase() == name.toLowerCase());
                  if (dup) return 'Ya existe una categoría con ese nombre';
                  return null;
                },
              ),
              const SizedBox(height: 16),
              Text('Ícono', style: theme.textTheme.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final key in iconKeys)
                    InkWell(
                      onTap: () => setState(() => _icon = key),
                      borderRadius: BorderRadius.circular(24),
                      child: CircleAvatar(
                        backgroundColor: _icon == key
                            ? Color(_color).withValues(alpha: 0.2)
                            : theme.colorScheme.surfaceContainerHighest,
                        child: Icon(
                          categoryIcon(key),
                          color: _icon == key
                              ? Color(_color)
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Text('Color', style: theme.textTheme.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in kCategoryColors)
                    InkWell(
                      onTap: () => setState(() => _color = c),
                      borderRadius: BorderRadius.circular(20),
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: Color(c),
                          shape: BoxShape.circle,
                          border: _color == c
                              ? Border.all(
                                  color: theme.colorScheme.onSurface, width: 3)
                              : null,
                        ),
                      ),
                    ),
                ],
              ),
              if (widget.kind == CategoryKind.expense) ...[
                const SizedBox(height: 16),
                Text('Cubo 50/30/20', style: theme.textTheme.labelLarge),
                const SizedBox(height: 4),
                Text(
                  'Para ver cómo repartes tu plata (opcional).',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final b in CategoryBucket.values)
                      ChoiceChip(
                        label: Text(b.label),
                        selected: _bucket == b,
                        onSelected: (sel) =>
                            setState(() => _bucket = sel ? b : null),
                      ),
                    ChoiceChip(
                      label: const Text('Sin clasificar'),
                      selected: _bucket == null,
                      onSelected: (sel) {
                        if (sel) setState(() => _bucket = null);
                      },
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving ? 'Guardando…' : 'Guardar categoría'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
