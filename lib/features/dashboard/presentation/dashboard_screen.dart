import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/navigation/home_tab.dart';
import 'package:guaca/core/widgets/friendly_error_view.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';
import 'package:guaca/features/accounts/presentation/widgets/account_form_sheet.dart';
import 'package:guaca/features/dashboard/presentation/dashboard_providers.dart';
import 'package:guaca/features/dashboard/presentation/widgets/accounts_summary_card.dart';
import 'package:guaca/features/dashboard/presentation/widgets/balance_hero.dart';
import 'package:guaca/features/dashboard/presentation/widgets/budget_summary_card.dart';
import 'package:guaca/features/dashboard/presentation/widgets/debt_summary_card.dart';
import 'package:guaca/features/dashboard/presentation/widgets/month_flow_card.dart';
import 'package:guaca/features/dashboard/presentation/widgets/recent_transactions_card.dart';
import 'package:guaca/features/budgets/presentation/budget_providers.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:guaca/features/reports/presentation/reports_providers.dart';
import 'package:guaca/features/reports/presentation/reports_screen.dart';
import 'package:guaca/features/settings/presentation/settings_screen.dart';
import 'package:guaca/features/transactions/data/transaction_view.dart';
import 'package:guaca/features/transactions/presentation/transaction_providers.dart';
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
  /// app abierta en segundo plano), refresca "este mes" en TODA la app, no solo
  /// en el Dashboard: Movimientos, Presupuesto y Reportes que estuvieran en
  /// "este mes" (sin que el usuario navegara) saltan al mes nuevo.
  void _refreshCurrentMonth() {
    final now = DateTime.now();
    final thisMonth = DateTime(now.year, now.month);
    if (ref.read(currentMonthProvider) != thisMonth) {
      ref.invalidate(currentMonthProvider);
      ref.read(selectedMonthProvider.notifier).syncToCurrentMonthIfAuto();
      ref.read(budgetMonthProvider.notifier).syncToCurrentMonthIfAuto();
      ref.read(reportMonthProvider.notifier).syncToCurrentMonthIfAuto();
    }
  }

  @override
  Widget build(BuildContext context) {
    final accountsAsync = ref.watch(accountsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Inicio'),
        actions: [
          IconButton(
            tooltip: 'Reportes',
            icon: const Icon(Icons.bar_chart_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const ReportsScreen()),
            ),
          ),
          IconButton(
            tooltip: 'Ajustes',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => SettingsScreen.open(context),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => TransactionEntrySheet.show(context),
        icon: const Icon(Icons.add),
        label: const Text('Movimiento'),
      ),
      body: accountsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => const FriendlyErrorView(),
        data: (accounts) {
          final total = ref.watch(totalBalanceProvider);
          final month = ref.watch(currentMonthProvider);
          final summary = ref.watch(currentMonthSummaryProvider);
          final budgetHighlight = ref.watch(budgetHighlightProvider);
          final debtSummary = ref.watch(debtSummaryProvider);
          final recent =
              ref.watch(recentTransactionsProvider).value ??
              const <TransactionView>[];

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              BalanceHero(total: total, month: summary),
              const SizedBox(height: 12),
              MonthFlowCard(month: month, summary: summary),
              if (budgetHighlight != null) ...[
                const SizedBox(height: 12),
                BudgetSummaryCard(
                  highlight: budgetHighlight,
                  onSeeAll: () => ref
                      .read(homeTabProvider.notifier)
                      .select(HomeTab.presupuesto),
                ),
              ],
              if (debtSummary != null) ...[
                const SizedBox(height: 12),
                DebtSummaryCard(
                  summary: debtSummary,
                  onSeeAll: () =>
                      ref.read(homeTabProvider.notifier).select(HomeTab.deudas),
                ),
              ],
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
