import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/widgets/friendly_error_view.dart';
import 'package:guaca/features/accounts/presentation/account_format.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';
import 'package:guaca/features/recurring/presentation/recurring_providers.dart';

/// Lista de cuentas **archivadas**, con acciones para restaurarlas o eliminarlas
/// definitivamente. Cierra el agujero de "archivar es un viaje sin retorno".
class ArchivedAccountsScreen extends ConsumerWidget {
  const ArchivedAccountsScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const ArchivedAccountsScreen()));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final archivedAsync = ref.watch(archivedAccountsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Cuentas archivadas')),
      body: archivedAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => const FriendlyErrorView(),
        data: (accounts) {
          if (accounts.isEmpty) return const _EmptyArchived();
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              for (final account in accounts)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: _ArchivedTile(account: account),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _ArchivedTile extends ConsumerWidget {
  final Account account;
  const _ArchivedTile({required this.account});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final balance = Money(signedBalance(account));
    return Card(
      child: ListTile(
        leading: AccountAvatar(account: account),
        title: Text(account.name),
        subtitle: Text(account.type.label),
        trailing: Wrap(
          spacing: 4,
          children: [
            Text(
              balance.format(),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: balance.isNegative ? theme.colorScheme.error : null,
              ),
            ),
            PopupMenuButton<String>(
              onSelected: (value) => _onAction(context, ref, value),
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'restore', child: Text('Restaurar')),
                PopupMenuItem(
                  value: 'delete',
                  child: Text('Eliminar definitivamente'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _onAction(
    BuildContext context,
    WidgetRef ref,
    String value,
  ) async {
    final repo = ref.read(accountRepositoryProvider);
    if (value == 'restore') {
      await repo.unarchiveAccount(account.id);
      return;
    }
    // delete: avisar TODO lo que se borra — movimientos Y pagos fijos (las
    // reglas recurrentes de la cuenta se van con ella por la FK; borrarlas
    // sin declararlo era pérdida de configuración silenciosa — auditoría
    // final L24).
    final count = await repo.transactionCount(account.id);
    final rules = await repo.recurringRuleCount(account.id);
    if (!context.mounted) return;
    final movs = count == 1 ? '1 movimiento' : '$count movimientos';
    final fijos = rules == 1 ? '1 pago fijo' : '$rules pagos fijos';
    final parts = <String>[
      if (count > 0) 'sus $movs',
      if (rules > 0) 'sus $fijos',
    ];
    final detalle = parts.isEmpty ? '' : ' y ${parts.join(' y ')}';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Eliminar definitivamente'),
        content: Text(
          'Se borrará "${account.name}"$detalle. Esta acción no se puede '
          'deshacer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await repo.deleteAccount(account.id);
    // Desagenda de inmediato los recordatorios de las reglas borradas
    // (accesorio: el próximo barrido igual los limpiaría).
    try {
      await ref
          .read(paymentReminderServiceProvider)
          .refreshSchedule(now: DateTime.now());
    } catch (_) {}
  }
}

class _EmptyArchived extends StatelessWidget {
  const _EmptyArchived();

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
              Icons.inventory_2_outlined,
              size: 56,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              'No tienes cuentas archivadas',
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Cuando archives una cuenta, aquí podrás restaurarla.',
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
