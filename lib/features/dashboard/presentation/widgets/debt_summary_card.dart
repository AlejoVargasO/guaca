import 'package:flutter/material.dart';
import 'package:guaca/features/debts/domain/dti.dart';
import 'package:guaca/features/debts/presentation/debt_format.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';

/// Resumen de deudas en el Dashboard: cuánto debo en total, cuántas deudas, y el
/// DTI (si se conoce el ingreso). Lleva a la pestaña Deudas. Divulgación
/// progresiva — el detalle y el plan viven en la pestaña.
class DebtSummaryCard extends StatelessWidget {
  final DebtSummary summary;
  final VoidCallback onSeeAll;

  const DebtSummaryCard({
    super.key,
    required this.summary,
    required this.onSeeAll,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dti = summary.dti;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Tus deudas', style: theme.textTheme.titleMedium),
                TextButton(onPressed: onSeeAll, child: const Text('Ver')),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 4, right: 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Debes en total',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(
                            summary.totalOwed.format(),
                            style: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        Text(
                          summary.debtCount == 1
                              ? '1 deuda'
                              : '${summary.debtCount} deudas',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (dti != null) _DtiChip(dti.level, dti.displayPercent),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DtiChip extends StatelessWidget {
  final DtiLevel level;
  final int percent;
  const _DtiChip(this.level, this.percent);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = level.colorFor(theme.brightness);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(level.icon, size: 16, color: color),
            const SizedBox(width: 4),
            Text(
              'DTI $percent%',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        Text(
          level.label,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurface,
          ),
        ),
      ],
    );
  }
}
