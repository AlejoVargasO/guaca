import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/features/debts/presentation/credit_payments_screen.dart';
import 'package:guaca/features/debts/presentation/debt_format.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';

/// Historial de deudas **saldadas** (créditos e informales), con la opción de
/// reabrirlas. Cierra el agujero de "marcar saldada es irreversible y el
/// historial que promete la tabla no se puede consultar".
class DebtHistoryScreen extends ConsumerWidget {
  const DebtHistoryScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const DebtHistoryScreen()));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final credits = ref.watch(settledCreditsProvider).value ?? const <Credit>[];
    final informal =
        ref.watch(settledInformalDebtsProvider).value ?? const <InformalDebt>[];

    return Scaffold(
      appBar: AppBar(title: const Text('Deudas saldadas')),
      body: (credits.isEmpty && informal.isEmpty)
          ? const _Empty()
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                for (final c in credits)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.check_circle_outline),
                      title: Text(c.name),
                      // El historial de pagos sigue disponible tras saldar —
                      // justo al terminar es cuando más se pregunta "¿cuánto
                      // interés pagué?" (review Slice 4); antes tocaba
                      // "Reabrir" solo para mirarlo.
                      subtitle: Text(
                        'Crédito · ${formatEa(c.tasaEa)} · toca para ver sus pagos',
                      ),
                      onTap: () => CreditPaymentsScreen.open(context, c),
                      trailing: TextButton(
                        onPressed: () =>
                            ref.read(creditRepositoryProvider).reopen(c.id),
                        child: const Text('Reabrir'),
                      ),
                    ),
                  ),
                for (final d in informal)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.check_circle_outline),
                      title: Text(d.personName),
                      subtitle: const Text('Deuda informal'),
                      trailing: TextButton(
                        onPressed: () => ref
                            .read(informalDebtRepositoryProvider)
                            .reopen(d.id),
                        child: const Text('Reabrir'),
                      ),
                    ),
                  ),
              ],
            ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          'Aún no has saldado ninguna deuda.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}
