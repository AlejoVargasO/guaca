import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/theme/app_colors.dart';
import 'package:guaca/features/goals/domain/goal_progress.dart';
import 'package:guaca/features/goals/presentation/goal_providers.dart';
import 'package:guaca/features/goals/presentation/widgets/goal_form_sheet.dart';

/// Pantalla de **metas de ahorro**: lista cada meta con su avance (saldo de la
/// cuenta de ahorro ligada) y el aporte mensual sugerido. El fondo de emergencia
/// es aparte (autocalculado).
class GoalsScreen extends ConsumerWidget {
  const GoalsScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const GoalsScreen()),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final goals = ref.watch(goalsWithProgressProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Metas de ahorro')),
      floatingActionButton: FloatingActionButton.extended(
        // heroTag único: esta pantalla se hace push sobre el IndexedStack de las
        // 5 pestañas (cuyos FABs coexisten); sin tag propio chocan los Hero.
        heroTag: 'goalsFab',
        onPressed: () => GoalFormSheet.show(context),
        icon: const Icon(Icons.add),
        label: const Text('Nueva meta'),
      ),
      body: goals.isEmpty
          ? _Empty(theme: theme)
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              itemCount: goals.length,
              separatorBuilder: (_, _) => const SizedBox(height: 12),
              itemBuilder: (_, i) => _GoalCard(progress: goals[i]),
            ),
    );
  }
}

class _Empty extends StatelessWidget {
  final ThemeData theme;
  const _Empty({required this.theme});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.flag_outlined,
                size: 48, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 12),
            Text(
              'Ahorra para tus sueños',
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Un viaje, el carro, diciembre… Crea una meta, lígala a una cuenta '
              'de ahorro y te decimos cuánto apartar cada mes.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

class _GoalCard extends StatelessWidget {
  final GoalProgress progress;
  const _GoalCard({required this.progress});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final good = AppColors.incomeFor(theme.brightness);
    final gp = progress;

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => GoalFormSheet.show(context, goal: gp.goal),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Semantics(
            excludeSemantics: true,
            label: gp.a11yLabel,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(gp.goal.name,
                          style: theme.textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                    ),
                    if (gp.hasDeadline)
                      Text(
                        MaterialLocalizations.of(context)
                            .formatMediumDate(gp.goal.deadline!),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: gp.progress,
                    minHeight: 8,
                    color: gp.achieved ? good : theme.colorScheme.primary,
                    backgroundColor: theme.colorScheme.surfaceContainerHighest,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  '${Money(gp.saved).format()} de ${Money(gp.target).format()}',
                  style:
                      theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 2),
                if (gp.achieved)
                  Row(
                    children: [
                      Icon(Icons.check_circle_outline, size: 16, color: good),
                      const SizedBox(width: 6),
                      Text('¡Meta cumplida!',
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: theme.colorScheme.onSurface)),
                    ],
                  )
                else
                  Text(
                    'Te faltan ${Money(gp.remaining).format()}. Aparta '
                    '~${Money(gp.suggestedMonthly).format()}/mes'
                    '${gp.hasDeadline ? ' para llegar a tiempo.' : ' (a 12 meses).'}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
