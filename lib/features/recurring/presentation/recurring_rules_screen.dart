import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/theme/app_colors.dart';
import 'package:guaca/core/widgets/friendly_error_view.dart';
import 'package:guaca/features/recurring/presentation/recurring_providers.dart';
import 'package:guaca/features/recurring/presentation/widgets/recurring_rule_form_sheet.dart';

/// Pantalla de gestión de los pagos/ingresos recurrentes ("Pagos fijos").
///
/// Es full-screen (se abre con `Navigator.push`, como Reportes/Ajustes): el
/// proyecto trata las 5 pestañas como tope, así que esto NO es una pestaña.
class RecurringRulesScreen extends ConsumerWidget {
  const RecurringRulesScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const RecurringRulesScreen()),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rulesAsync = ref.watch(allRecurringRulesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Pagos fijos')),
      floatingActionButton: FloatingActionButton.extended(
        // heroTag único: esta pantalla se abre con push SOBRE el Inicio, que ya
        // tiene su propio FAB (con el tag por defecto). Sin un tag distinto,
        // ambos compartirían el hero por defecto y la transición lanzaría
        // "multiple heroes share the same tag".
        heroTag: 'recurringRulesFab',
        onPressed: () => RecurringRuleFormSheet.show(context),
        icon: const Icon(Icons.add),
        label: const Text('Pago fijo'),
      ),
      body: rulesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => const FriendlyErrorView(),
        data: (rules) {
          if (rules.isEmpty) return const _EmptyState();
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              for (final rule in rules)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: _RuleTile(rule: rule),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _RuleTile extends ConsumerWidget {
  final RecurringRule rule;
  const _RuleTile({required this.rule});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final today = ref.watch(todayProvider);
    final isIncome = rule.type == TransactionType.income;
    final color = isIncome
        ? AppColors.incomeFor(theme.brightness)
        : AppColors.expenseFor(theme.brightness);
    final dueDate = DateTime(
        rule.nextDueDate.year, rule.nextDueDate.month, rule.nextDueDate.day);
    final isDue = rule.isActive && !dueDate.isAfter(today);
    // Solo las reglas en modo recordatorio se confirman a mano; las automáticas
    // se registran solas al abrir la app.
    final canConfirm = isDue && !rule.autoRegister;

    final parts = <String>[
      frequencyLabel(rule.frequency),
      'próx. ${MaterialLocalizations.of(context).formatMediumDate(rule.nextDueDate)}',
      rule.autoRegister ? 'Automático' : 'Recordatorio',
    ];

    return Card(
      child: Column(
        children: [
          ListTile(
            leading: CircleAvatar(
              backgroundColor: color.withValues(alpha: 0.15),
              child: Icon(isIncome ? Icons.north_east : Icons.south_west,
                  color: color),
            ),
            title: Text(
              rule.isActive ? rule.name : '${rule.name} (pausada)',
            ),
            subtitle: Text(parts.join(' · ')),
            trailing: Text(
              Money(rule.amount).format(),
              style: theme.textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            onTap: () => RecurringRuleFormSheet.show(context, rule: rule),
          ),
          if (canConfirm)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '¿Ya lo pagaste?',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  FilledButton.tonal(
                    onPressed: () => _confirm(context, ref),
                    child: const Text('Sí, registrar'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _confirm(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final today = ref.read(todayProvider);
    try {
      await ref
          .read(recurringEngineServiceProvider)
          .registerOnce(rule, today: today);
      // Reagenda el recordatorio al nuevo vencimiento (accesorio).
      try {
        await ref
            .read(paymentReminderServiceProvider)
            .refreshSchedule(now: DateTime.now());
      } catch (_) {}
      messenger.showSnackBar(
        SnackBar(content: Text('Registrado: ${rule.name}')),
      );
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text('No se pudo registrar. Inténtalo de nuevo.')),
      );
    }
  }
}

/// Estado vacío: invita a crear el primer pago fijo.
class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.event_repeat_outlined,
                size: 64, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text(
              'Aún no tienes pagos fijos',
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Programa el arriendo, la nómina, las suscripciones… y te '
              'recordamos —o los anotamos solos— cuando vencen.',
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
