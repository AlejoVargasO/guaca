import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/widgets/friendly_error_view.dart';
import 'package:guaca/core/widgets/labeled_figure.dart';
import 'package:guaca/features/budgets/domain/budget_status.dart';
import 'package:guaca/features/budgets/presentation/budget_format.dart';
import 'package:guaca/features/budgets/presentation/budget_providers.dart';
import 'package:guaca/features/budgets/presentation/widgets/budget_form_sheet.dart';
import 'package:guaca/features/budgets/presentation/widgets/budget_row.dart';
import 'package:guaca/features/transactions/presentation/transaction_providers.dart';
import 'package:guaca/features/transactions/presentation/widgets/month_navigator.dart';

/// Pantalla de Presupuesto: por mes, una fila por categoría con su semáforo.
class BudgetScreen extends ConsumerWidget {
  const BudgetScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(budgetMonthProvider);
    final statusesAsync = ref.watch(budgetStatusesProvider(month));
    // ¿El mes anterior tiene presupuestos que copiar? (para el estado vacío)
    final previousMonth = DateTime(month.year, month.month - 1);
    final canCopyPrevious =
        (ref.watch(monthBudgetsProvider(previousMonth)).value ?? const [])
            .isNotEmpty;

    return Scaffold(
      appBar: AppBar(title: const Text('Presupuesto')),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'budgetFab', // único entre las pestañas del IndexedStack
        onPressed: () => BudgetFormSheet.show(context),
        icon: const Icon(Icons.add),
        label: const Text('Fijar límite'),
      ),
      body: Column(
        children: [
          MonthNavigator(
            month: month,
            canGoNext: isBeforeCurrentMonth(month),
            onPrevious: () => ref.read(budgetMonthProvider.notifier).previous(),
            onNext: () => ref.read(budgetMonthProvider.notifier).next(),
          ),
          Expanded(
            child: statusesAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => const FriendlyErrorView(),
              data: (statuses) {
                if (statuses.isEmpty) {
                  return _BudgetEmptyState(
                    canCopyPrevious: canCopyPrevious,
                    onCopyPrevious: () => _copyPrevious(context, ref, month),
                  );
                }
                return ListView(
                  padding: const EdgeInsets.only(bottom: 96),
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                      child: _BudgetHeader(statuses: statuses),
                    ),
                    for (final status in statuses)
                      BudgetRow(
                        status: status,
                        onTap: () =>
                            BudgetFormSheet.show(context, existing: status),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _copyPrevious(
      BuildContext context, WidgetRef ref, DateTime month) async {
    final copied = await ref.read(budgetRepositoryProvider).copyFromPreviousMonth(
          year: month.year,
          month: month.month,
        );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(copied > 0
            ? 'Copiamos $copied presupuestos del mes pasado.'
            : 'No había presupuestos en el mes pasado.'),
      ),
    );
  }
}

/// Encabezado con los totales del mes: presupuestado, gastado y disponible, una
/// barra global y el nivel del semáforo (ícono + texto, no solo color). Solo se
/// muestra cuando hay presupuestos.
class _BudgetHeader extends StatelessWidget {
  final List<BudgetStatus> statuses;

  const _BudgetHeader({required this.statuses});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final totalLimit = statuses.fold<int>(0, (s, x) => s + x.limit.pesos);
    final totalSpent = statuses.fold<int>(0, (s, x) => s + x.spent.pesos);
    final available = totalLimit - totalSpent;
    final fraction = totalLimit == 0 ? 0.0 : totalSpent / totalLimit;
    final level = budgetLevelFor(fraction);
    final levelColor = level.colorFor(theme.brightness);
    final onSurface = theme.colorScheme.onSurface;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                LabeledFigure(
                    label: 'Presupuestado',
                    text: Money(totalLimit).format(),
                    color: onSurface),
                LabeledFigure(
                    label: 'Gastado',
                    text: Money(totalSpent).format(),
                    color: onSurface),
                LabeledFigure(
                    label: 'Disponible',
                    text: Money(available).format(),
                    color: onSurface),
              ],
            ),
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: fraction.clamp(0.0, 1.0),
                minHeight: 8,
                color: levelColor,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Icon(level.icon, size: 16, color: levelColor),
                const SizedBox(width: 6),
                Text(
                  level.label,
                  style: theme.textTheme.labelMedium
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Estado vacío: invita a fijar el primer presupuesto y, si hay algo que copiar,
/// ofrece copiar el mes pasado.
class _BudgetEmptyState extends StatelessWidget {
  final bool canCopyPrevious;
  final VoidCallback onCopyPrevious;

  const _BudgetEmptyState({
    required this.canCopyPrevious,
    required this.onCopyPrevious,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.savings_outlined,
                size: 64, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text('Aún no tienes presupuestos',
                style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              'Ponle un tope mensual a tus categorías de gasto y te avisamos cuando te acerques.',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
            if (canCopyPrevious) ...[
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: onCopyPrevious,
                icon: const Icon(Icons.copy_all_outlined),
                label: const Text('Copiar límites del mes pasado'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
