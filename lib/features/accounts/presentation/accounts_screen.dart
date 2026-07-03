import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';
import 'package:guaca/features/accounts/presentation/archived_accounts_screen.dart';
import 'package:guaca/features/accounts/presentation/widgets/account_card.dart';
import 'package:guaca/features/accounts/presentation/widgets/account_form_sheet.dart';

/// Pantalla principal de Cuentas: saldo total + lista de cuentas.
class AccountsScreen extends ConsumerWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accountsAsync = ref.watch(accountsProvider);
    final hasArchived =
        (ref.watch(archivedAccountsProvider).value ?? const []).isNotEmpty;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Cuentas'),
        actions: [
          if (hasArchived)
            IconButton(
              tooltip: 'Cuentas archivadas',
              icon: const Icon(Icons.inventory_2_outlined),
              onPressed: () => ArchivedAccountsScreen.open(context),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'accountsFab', // único entre las pestañas del IndexedStack
        onPressed: () => AccountFormSheet.show(context),
        icon: const Icon(Icons.add),
        label: const Text('Cuenta'),
      ),
      body: accountsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(child: Text('Error: $error')),
        data: (accounts) {
          if (accounts.isEmpty) return const _EmptyState();
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              // Solo con las TRES fuentes cargadas: un parcial (cuentas sin
              // deudas) inflaría el total un instante en frío (diferido E4).
              if (ref.watch(totalBalanceReadyProvider)) ...[
                _TotalHeader(total: ref.watch(totalBalanceProvider)),
                const SizedBox(height: 12),
              ],
              for (final account in accounts)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: AccountCard(
                    account: account,
                    onTap: () =>
                        AccountFormSheet.show(context, account: account),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// Encabezado con el saldo total de todas las cuentas.
class _TotalHeader extends StatelessWidget {
  final Money total;
  const _TotalHeader({required this.total});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      color: theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Saldo total',
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              total.format(),
              style: theme.textTheme.headlineMedium?.copyWith(
                fontWeight: FontWeight.bold,
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Estado vacío: invita a crear la primera cuenta.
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
              Icons.account_balance_wallet_outlined,
              size: 64,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              'Aún no tienes cuentas',
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Agrega tu efectivo, bancos y billeteras para empezar a controlar tu plata.',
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
