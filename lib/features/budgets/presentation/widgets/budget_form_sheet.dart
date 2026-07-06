import 'package:flutter/material.dart';
import 'package:guaca/core/widgets/sheet_insets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/money/money_input.dart';
import 'package:guaca/features/budgets/domain/budget_status.dart';
import 'package:guaca/features/budgets/presentation/budget_providers.dart';
import 'package:guaca/features/categories/presentation/category_icons.dart';
import 'package:guaca/features/categories/presentation/category_providers.dart';
import 'package:guaca/features/categories/presentation/widgets/category_avatar.dart';

/// Hoja inferior para **fijar o editar** el límite de presupuesto de una
/// categoría en el mes seleccionado. Mismo molde que `TransactionEntrySheet`.
class BudgetFormSheet extends ConsumerStatefulWidget {
  final BudgetStatus? existing;

  const BudgetFormSheet({super.key, this.existing});

  bool get isEditing => existing != null;

  static Future<void> show(BuildContext context, {BudgetStatus? existing}) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => BudgetFormSheet(existing: existing),
    );
  }

  @override
  ConsumerState<BudgetFormSheet> createState() => _BudgetFormSheetState();
}

class _BudgetFormSheetState extends ConsumerState<BudgetFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _limitController;
  int? _categoryId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _limitController = TextEditingController(
      text: e != null ? groupThousands(e.limit.pesos) : '',
    );
    _categoryId = e?.categoryId;
  }

  @override
  void dispose() {
    _limitController.dispose();
    super.dispose();
  }

  int _parseLimit() => moneyOrZero(_limitController.text);

  Future<void> _save(DateTime month) async {
    if (!_formKey.currentState!.validate()) return;
    final categoryId = _categoryId;
    if (categoryId == null) return;

    setState(() => _saving = true);
    try {
      await ref.read(budgetRepositoryProvider).setBudget(
            categoryId: categoryId,
            year: month.year,
            month: month.month,
            monthlyLimit: _parseLimit(),
          );
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('No se pudo guardar el presupuesto. Inténtalo de nuevo.')),
      );
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete(DateTime month) async {
    await ref.read(budgetRepositoryProvider).removeBudget(
          categoryId: widget.existing!.categoryId,
          year: month.year,
          month: month.month,
        );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = sheetBottomInset(context);
    final month = ref.watch(budgetMonthProvider);
    final isEditing = widget.isEditing;

    // Para el alta: categorías de gasto que aún no tienen presupuesto este mes.
    // El conjunto "ya presupuestadas" se deriva de monthBudgetsProvider (que NO
    // depende del stream de transacciones): así, aunque el gasto del mes aún
    // cargue, el selector nunca ofrece una categoría ya presupuestada (evita
    // sobrescribir un límite existente sin avisar).
    final allExpense =
        ref.watch(expenseCategoriesProvider).value ?? const <Category>[];
    final budgeted = (ref.watch(monthBudgetsProvider(month)).value ?? const [])
        .map((v) => v.budget.categoryId)
        .toSet();
    final available = allExpense.where((c) => !budgeted.contains(c.id)).toList();
    final noneAvailable = !isEditing && available.isEmpty;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isEditing ? 'Editar límite' : 'Fijar límite',
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              if (isEditing)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: CategoryAvatar(
                    colorArgb: widget.existing!.categoryColor,
                    iconKey: widget.existing!.categoryIcon,
                  ),
                  title: Text(widget.existing!.categoryName),
                )
              else if (noneAvailable)
                Card(
                  color: theme.colorScheme.surfaceContainerHighest,
                  child: const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Ya pusiste un tope a todas tus categorías de gasto este mes.',
                    ),
                  ),
                )
              else
                DropdownButtonFormField<int>(
                  initialValue: _categoryId,
                  decoration: const InputDecoration(labelText: 'Categoría'),
                  items: [
                    for (final c in available)
                      DropdownMenuItem(
                        value: c.id,
                        child: Row(
                          children: [
                            Icon(categoryIcon(c.icon),
                                size: 18, color: Color(c.color)),
                            const SizedBox(width: 8),
                            Text(c.name),
                          ],
                        ),
                      ),
                  ],
                  onChanged: (v) => setState(() => _categoryId = v),
                  validator: (v) => v == null ? 'Elige una categoría' : null,
                ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _limitController,
                decoration: const InputDecoration(
                  labelText: 'Límite mensual',
                  prefixText: r'$ ',
                ),
                style: theme.textTheme.headlineSmall,
                keyboardType: TextInputType.number,
                inputFormatters: [ThousandsSeparatorInputFormatter()],
                validator: (v) =>
                    validateMoney(v, emptyMessage: 'Escribe un límite'),
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed:
                    _saving || noneAvailable ? null : () => _save(month),
                child: Text(_saving ? 'Guardando…' : 'Guardar límite'),
              ),
              if (isEditing) ...[
                const SizedBox(height: 4),
                TextButton.icon(
                  onPressed: _saving ? null : () => _delete(month),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Quitar presupuesto'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
