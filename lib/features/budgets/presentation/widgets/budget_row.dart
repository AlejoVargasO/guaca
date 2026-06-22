import 'package:flutter/material.dart';
import 'package:guaca/features/budgets/domain/budget_status.dart';
import 'package:guaca/features/budgets/presentation/budget_format.dart';
import 'package:guaca/features/categories/presentation/widgets/category_avatar.dart';

/// Fila de presupuesto de una categoría: avatar, nombre, barra de progreso
/// gastado/límite, badge de semáforo (ícono + texto, el color va en el ícono y
/// la barra) y el restante (o el sobregiro). Tocar la fila edita el límite.
class BudgetRow extends StatelessWidget {
  final BudgetStatus status;
  final VoidCallback onTap;

  const BudgetRow({super.key, required this.status, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final level = status.level;
    final levelColor = level.colorFor(theme.brightness);
    final remainingLabel = status.isOverBudget
        ? 'Sobregiro ${status.overspent.format()}'
        : 'Quedan ${status.remaining.format()}';

    return InkWell(
      onTap: onTap,
      child: Semantics(
        label: '${status.categoryName}: gastado ${status.spent.format()} '
            'de ${status.limit.format()}, ${level.label}',
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CategoryAvatar(
                    colorArgb: status.categoryColor,
                    iconKey: status.categoryIcon,
                    radius: 18,
                    iconSize: 18,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      status.categoryArchived
                          ? '${status.categoryName} · archivada'
                          : status.categoryName,
                      style: theme.textTheme.titleSmall,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  _LevelBadge(level: level, color: levelColor),
                ],
              ),
              const SizedBox(height: 8),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: status.progress,
                  minHeight: 8,
                  color: levelColor,
                  backgroundColor: theme.colorScheme.surfaceContainerHighest,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '${status.spent.format()} de ${status.limit.format()}',
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Text(
                        remainingLabel,
                        style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurface,
                            fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Insignia del semáforo: ícono (en el color del nivel) + texto legible.
class _LevelBadge extends StatelessWidget {
  final BudgetLevel level;
  final Color color;

  const _LevelBadge({required this.level, required this.color});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(level.icon, size: 16, color: color),
        const SizedBox(width: 4),
        Text(
          level.label,
          style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurface, fontWeight: FontWeight.w600),
        ),
      ],
    );
  }
}
