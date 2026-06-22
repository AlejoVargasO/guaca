import 'package:flutter/material.dart';
import 'package:guaca/features/budgets/domain/budget_status.dart';
import 'package:guaca/features/budgets/presentation/budget_format.dart';

/// Resumen de presupuestos en el Dashboard: el caso más crítico del mes en curso
/// (divulgación progresiva — no lista todos). Lleva a la pestaña Presupuesto.
class BudgetSummaryCard extends StatelessWidget {
  final BudgetHighlight highlight;
  final VoidCallback onSeeAll;

  const BudgetSummaryCard({
    super.key,
    required this.highlight,
    required this.onSeeAll,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final worst = highlight.worst;
    final level = worst.level;
    final levelColor = level.colorFor(theme.brightness);
    final message = switch (level) {
      BudgetLevel.over =>
        '${worst.categoryName}: te pasaste por ${worst.overspent.format()}',
      BudgetLevel.danger => '${worst.categoryName}: casi al tope',
      BudgetLevel.warning => '${worst.categoryName}: atención',
      BudgetLevel.ok => 'Vas al día con tus presupuestos',
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Presupuesto del mes',
                    style: theme.textTheme.titleMedium),
                TextButton(onPressed: onSeeAll, child: const Text('Ver')),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 4, right: 8),
              child: Row(
                children: [
                  Icon(level.icon, color: levelColor),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          message,
                          style: theme.textTheme.bodyLarge
                              ?.copyWith(fontWeight: FontWeight.w600),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 8),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: LinearProgressIndicator(
                            value: worst.progress,
                            minHeight: 8,
                            color: levelColor,
                            backgroundColor:
                                theme.colorScheme.surfaceContainerHighest,
                          ),
                        ),
                        if (highlight.alertCount > 0) ...[
                          const SizedBox(height: 6),
                          Text(
                            highlight.alertCount == 1
                                ? '1 categoría en alerta'
                                : '${highlight.alertCount} categorías en alerta',
                            style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
