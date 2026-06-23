import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/theme/app_colors.dart';
import 'package:guaca/features/goals/domain/goal_progress.dart';
import 'package:guaca/features/goals/presentation/goal_providers.dart';

/// Resumen de las metas de ahorro en el Inicio: cuántas hay y un vistazo a la más
/// pendiente. Lleva a la pantalla de metas. Siempre visible (con invitación si no
/// hay ninguna) para ser descubrible y servir de ancla al tour.
class GoalsSummaryCard extends ConsumerWidget {
  final VoidCallback onSeeAll;
  const GoalsSummaryCard({super.key, required this.onSeeAll});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final goals = ref.watch(goalsWithProgressProvider);
    final hasGoals = goals.isNotEmpty;

    // Destaca la primera meta sin cumplir (o la primera, si todas están listas).
    GoalProgress? highlight;
    if (hasGoals) {
      highlight = goals.firstWhere((g) => !g.achieved, orElse: () => goals.first);
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Metas de ahorro', style: theme.textTheme.titleMedium),
                TextButton(
                  onPressed: onSeeAll,
                  child: Text(hasGoals ? 'Ver' : 'Crear'),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 4, right: 8),
              child: !hasGoals
                  ? Text(
                      'Ahorra para tus sueños: un viaje, el carro, diciembre. '
                      'Crea una meta y te decimos cuánto apartar cada mes.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                  : _Highlight(count: goals.length, gp: highlight!),
            ),
          ],
        ),
      ),
    );
  }
}

class _Highlight extends StatelessWidget {
  final int count;
  final GoalProgress gp;
  const _Highlight({required this.count, required this.gp});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final good = AppColors.incomeFor(theme.brightness);
    final pct = (gp.progress * 100).round();
    final countLabel = count == 1 ? '1 meta activa' : '$count metas activas';

    return Semantics(
      // La barra no se anuncia sola: damos un resumen único, como las tarjetas
      // hermanas (fondo de emergencia, cubos).
      excludeSemantics: true,
      label: '$countLabel. ${gp.a11yLabel}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            countLabel,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: Text(gp.goal.name,
                    style: theme.textTheme.bodyMedium,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis),
              ),
              Text('$pct%',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: gp.achieved ? good : theme.colorScheme.primary,
                  )),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: LinearProgressIndicator(
              value: gp.progress,
              minHeight: 6,
              color: gp.achieved ? good : theme.colorScheme.primary,
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '${Money(gp.saved).format()} de ${Money(gp.target).format()}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
