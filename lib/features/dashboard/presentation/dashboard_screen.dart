import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/navigation/home_tab.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';
import 'package:guaca/features/accounts/presentation/widgets/account_form_sheet.dart';
import 'package:guaca/features/dashboard/presentation/dashboard_providers.dart';
import 'package:guaca/features/dashboard/presentation/widgets/accounts_summary_card.dart';
import 'package:guaca/features/dashboard/presentation/widgets/balance_hero.dart';
import 'package:guaca/features/dashboard/presentation/widgets/month_flow_card.dart';
import 'package:guaca/features/dashboard/presentation/widgets/recent_transactions_card.dart';
import 'package:guaca/features/transactions/data/transaction_view.dart';
import 'package:guaca/features/transactions/presentation/widgets/transaction_entry_sheet.dart';

/// Pantalla de Inicio: el "dashboard calmado".
///
/// Un número héroe (saldo total) y, debajo, divulgación progresiva: flujo del
/// mes, resumen de cuentas y movimientos recientes. Mantiene el botón de captura
/// a mano (registrar un movimiento es la acción #1 de la app).
class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _refreshCurrentMonth);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// Al volver a primer plano, si cambió el mes (cruzamos el fin de mes con la
  /// app abierta en segundo plano), invalida el mes en curso para que "este mes"
  /// no se quede mostrando datos de un mes que ya pasó.
  void _refreshCurrentMonth() {
    final now = DateTime.now();
    final thisMonth = DateTime(now.year, now.month);
    if (ref.read(currentMonthProvider) != thisMonth) {
      ref.invalidate(currentMonthProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accountsAsync = ref.watch(accountsProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Inicio')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => TransactionEntrySheet.show(context),
        icon: const Icon(Icons.add),
        label: const Text('Movimiento'),
      ),
      body: accountsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => const _DashboardError(),
        data: (accounts) {
          final total = ref.watch(totalBalanceProvider);
          final month = ref.watch(currentMonthProvider);
          final summary = ref.watch(currentMonthSummaryProvider);
          final recent = ref.watch(recentTransactionsProvider).value ??
              const <TransactionView>[];

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              BalanceHero(total: total, month: summary),
              const SizedBox(height: 12),
              MonthFlowCard(month: month, summary: summary),
              const SizedBox(height: 12),
              AccountsSummaryCard(
                accounts: accounts,
                onSeeAll: () =>
                    ref.read(homeTabProvider.notifier).select(HomeTab.cuentas),
                onAddAccount: () => AccountFormSheet.show(context),
              ),
              const SizedBox(height: 12),
              RecentTransactionsCard(
                recent: recent,
                onSeeAll: () => ref
                    .read(homeTabProvider.notifier)
                    .select(HomeTab.movimientos),
                onTapItem: (view) =>
                    TransactionEntrySheet.show(context, existing: view),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Estado de error en tono amable y en español (en vez del volcado técnico).
class _DashboardError extends StatelessWidget {
  const _DashboardError();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_outlined,
                size: 56, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 16),
            Text(
              'No pudimos cargar tu información.',
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Vuelve a abrir la app o inténtalo de nuevo en un momento.',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
