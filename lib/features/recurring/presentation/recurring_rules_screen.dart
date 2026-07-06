import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/theme/app_colors.dart';
import 'package:guaca/core/widgets/friendly_error_view.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:guaca/features/recurring/data/recurring_engine_service.dart';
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

class _RuleTile extends ConsumerStatefulWidget {
  final RecurringRule rule;
  const _RuleTile({required this.rule});

  @override
  ConsumerState<_RuleTile> createState() => _RuleTileState();
}

class _RuleTileState extends ConsumerState<_RuleTile> {
  /// Guard de doble-tap: "Sí, registrar" crea dinero real y sin esto un
  /// segundo tap en la ventana del await registraba el movimiento dos veces
  /// (mismo patrón `_saving` de los form sheets; auditoría final H3).
  bool _confirming = false;

  @override
  Widget build(BuildContext context) {
    final rule = widget.rule;
    final theme = Theme.of(context);
    final today = ref.watch(todayProvider);
    final isIncome = rule.type == TransactionType.income;
    final color = isIncome
        ? AppColors.incomeFor(theme.brightness)
        : AppColors.expenseFor(theme.brightness);
    final dueDate = DateTime(
      rule.nextDueDate.year,
      rule.nextDueDate.month,
      rule.nextDueDate.day,
    );
    final isDue = rule.isActive && !dueDate.isAfter(today);
    // ¿La cuenta de la regla está archivada? Registrar sobre ella movería
    // dinero invisible (auditoría final M8): se marca el tile y se oculta el
    // botón de confirmar; la regla sigue editable para reasignarla.
    final allAccounts = ref.watch(allAccountsProvider).value;
    final accountMatches = (allAccounts ?? const <Account>[]).where(
      (a) => a.id == rule.accountId,
    );
    final accountArchived =
        accountMatches.isNotEmpty && accountMatches.first.archived;
    // Fuente tarjeta (v18): se muestra "con <tarjeta>" y, si la tarjeta ya no
    // existe (solo posible vía un respaldo raro; borrarla está bloqueado), se
    // marca y se bloquea la confirmación — simétrico a la cuenta archivada.
    // Se busca entre TODOS los créditos: una saldada sigue siendo usable.
    final allCredits = ref.watch(allCreditsProvider).value;
    final creditMatches = (allCredits ?? const <Credit>[]).where(
      (c) => c.id == rule.creditId,
    );
    final creditName = creditMatches.isEmpty ? null : creditMatches.first.name;
    final creditMissing =
        rule.creditId != null && allCredits != null && creditMatches.isEmpty;
    // Fuera de rango: el vencimiento mostrado ya superó la fecha de fin — el
    // motor jamás la registraría, así que tampoco se ofrece confirmarla.
    final end = rule.endDate;
    final withinEnd =
        end == null || !dueDate.isAfter(DateTime(end.year, end.month, end.day));
    // Solo las reglas en modo recordatorio se confirman a mano; las automáticas
    // se registran solas al abrir la app.
    final canConfirm =
        isDue &&
        !rule.autoRegister &&
        withinEnd &&
        !accountArchived &&
        !creditMissing;

    final parts = <String>[
      frequencyLabel(rule.frequency),
      'próx. ${MaterialLocalizations.of(context).formatMediumDate(rule.nextDueDate)}',
      rule.autoRegister ? 'Automático' : 'Recordatorio',
      if (creditName != null) 'con $creditName',
      if (accountArchived) 'cuenta archivada',
      if (creditMissing) 'tarjeta eliminada',
    ];

    return Card(
      child: Column(
        children: [
          ListTile(
            leading: CircleAvatar(
              backgroundColor: color.withValues(alpha: 0.15),
              child: Icon(
                isIncome ? Icons.north_east : Icons.south_west,
                color: color,
              ),
            ),
            title: Text(rule.isActive ? rule.name : '${rule.name} (pausada)'),
            subtitle: Text(parts.join(' · ')),
            trailing: Text(
              Money(rule.amount).format(),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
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
                      isIncome ? '¿Ya lo recibiste?' : '¿Ya lo pagaste?',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  FilledButton.tonal(
                    onPressed: _confirming ? null : _confirm,
                    child: Text(_confirming ? 'Registrando…' : 'Sí, registrar'),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _confirm() async {
    if (_confirming) return;
    setState(() => _confirming = true);
    final rule = widget.rule;
    final messenger = ScaffoldMessenger.of(context);
    final today = ref.read(todayProvider);
    try {
      final result = await ref
          .read(recurringEngineServiceProvider)
          .registerOnce(rule, today: today);
      // Reagenda el recordatorio al nuevo vencimiento (accesorio).
      try {
        await ref
            .read(paymentReminderServiceProvider)
            .refreshSchedule(now: DateTime.now());
      } catch (_) {}
      final message = switch (result) {
        RegisterOnceResult.created => 'Registrado: ${rule.name}',
        RegisterOnceResult.alreadyExecuted => 'Este pago ya estaba registrado.',
        RegisterOnceResult.pastEndDate =>
          'Este pago fijo ya pasó su fecha de fin; quedó pausado.',
        RegisterOnceResult.accountArchived =>
          'La cuenta de este pago fijo está archivada. Edítalo para '
              'cambiarla, o desarchiva la cuenta.',
        RegisterOnceResult.creditMissing =>
          'La tarjeta de este pago fijo ya no existe. Edítalo para '
              'cambiar la fuente.',
      };
      messenger.showSnackBar(SnackBar(content: Text(message)));
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('No se pudo registrar. Inténtalo de nuevo.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _confirming = false);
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
            Icon(
              Icons.event_repeat_outlined,
              size: 64,
              color: theme.colorScheme.primary,
            ),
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
