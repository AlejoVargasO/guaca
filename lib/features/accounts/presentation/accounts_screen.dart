import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/widgets/friendly_error_view.dart';
import 'package:guaca/features/accounts/domain/account_yield.dart';
import 'package:guaca/features/accounts/presentation/account_format.dart';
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
        error: (error, _) => const FriendlyErrorView(),
        data: (accounts) {
          if (accounts.isEmpty) return const _EmptyState();
          // El header suma LO LISTADO (las cuentas de abajo), no "Tu dinero"
          // (activos − deudas): con cualquier deuda de tarjeta el total global
          // no cuadraba con las tarjetas visibles y parecía que faltaba plata
          // (auditoría final M16). "Tu dinero" vive en el Inicio. Al depender
          // solo de la lista ya cargada, no necesita el gate anti-parcial (E4).
          final totalEnCuentas = accounts.fold<int>(
            0,
            (sum, account) => sum + signedBalance(account),
          );
          final totalYield = totalProjectedMonthlyYield(accounts);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              _TotalHeader(
                total: Money(totalEnCuentas),
                monthlyYield: Money(totalYield),
              ),
              const SizedBox(height: 12),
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

/// Encabezado con la suma de las cuentas listadas (solo activos; las deudas
/// de tarjeta viven en Deudas y "Tu dinero" —activos − deudas— en el Inicio).
/// Si alguna cuenta rinde, muestra el rendimiento mensual proyectado total.
class _TotalHeader extends StatelessWidget {
  final Money total;
  final Money monthlyYield;
  const _TotalHeader({required this.total, required this.monthlyYield});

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
              'Total en cuentas',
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
            if (monthlyYield.pesos > 0) ...[
              const SizedBox(height: 4),
              Text(
                'Rindiendo ~${monthlyYield.format()}/mes',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onPrimaryContainer.withValues(
                    alpha: 0.85,
                  ),
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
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
