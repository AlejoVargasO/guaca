import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/navigation/home_tab.dart';
import 'package:guaca/core/tutorial/tutorial_keys.dart';
import 'package:guaca/features/settings/data/backup_service.dart'
    show BackupService;
import 'package:guaca/core/widgets/friendly_error_view.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';
import 'package:guaca/features/accounts/presentation/widgets/account_form_sheet.dart';
import 'package:guaca/features/dashboard/presentation/dashboard_providers.dart';
import 'package:guaca/features/dashboard/presentation/widgets/first_steps_card.dart';
import 'package:guaca/features/dashboard/presentation/widgets/accounts_summary_card.dart';
import 'package:guaca/features/dashboard/presentation/widgets/balance_hero.dart';
import 'package:guaca/features/dashboard/presentation/widgets/budget_summary_card.dart';
import 'package:guaca/features/dashboard/presentation/widgets/buckets_summary_card.dart';
import 'package:guaca/features/dashboard/presentation/widgets/debt_summary_card.dart';
import 'package:guaca/features/dashboard/presentation/widgets/goals_summary_card.dart';
import 'package:guaca/features/dashboard/presentation/widgets/month_flow_card.dart';
import 'package:guaca/features/dashboard/presentation/widgets/recent_transactions_card.dart';
import 'package:guaca/features/emergency/presentation/emergency_fund_screen.dart';
import 'package:guaca/features/emergency/presentation/emergency_providers.dart';
import 'package:guaca/features/emergency/presentation/widgets/emergency_fund_card.dart';
import 'package:guaca/features/goals/presentation/goal_providers.dart';
import 'package:guaca/features/goals/presentation/goals_screen.dart';
import 'package:guaca/features/budgets/presentation/budget_providers.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:guaca/features/recurring/presentation/recurring_providers.dart';
import 'package:guaca/features/recurring/presentation/recurring_rules_screen.dart';
import 'package:guaca/features/recurring/presentation/widgets/recurring_summary_card.dart';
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
  Timer? _monthRolloverTimer;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _onResume);
    _scheduleMonthRollover();
  }

  /// Al volver a primer plano: refresca "este mes" y corre el motor de
  /// recurrencias (un día pudo cambiar mientras la app estaba en segundo plano).
  void _onResume() {
    _refreshCurrentMonth();
    _refreshRecurring();
  }

  /// Re-evalúa "hoy" y procesa las recurrencias vencidas + reagenda los
  /// recordatorios. Accesorio: un fallo no debe afectar la pantalla.
  Future<void> _refreshRecurring() async {
    ref.invalidate(todayProvider);
    // Con una restauración de respaldo en curso NO se barre: el picker manda
    // la app a segundo plano y este resume escribiría calendarios/saldos del
    // mundo viejo sobre los datos recién restaurados (review F3). El propio
    // flujo de restaurar re-barre al terminar.
    if (BackupService.restoreInFlight) return;
    try {
      final now = DateTime.now();
      final today = DateTime(now.year, now.month, now.day);
      await ref
          .read(recurringEngineServiceProvider)
          .runDueAutoRegistrations(today: today);
      await ref.read(cardFeeServiceProvider).chargeDueCardFees(today: today);
      await ref
          .read(paymentReminderServiceProvider)
          .refreshSchedule(now: DateTime.now());
    } catch (_) {
      // El motor es accesorio; la pantalla ya está montada.
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _monthRolloverTimer?.cancel();
    super.dispose();
  }

  /// Programa un disparo a la PRÓXIMA MEDIANOCHE (diario, no mensual). Cubre a
  /// la app en PRIMER PLANO cruzando un cambio de día, donde `onResume` nunca
  /// llega: "este mes" se quedaba en el mes viejo (hallazgo N35) y, además, el
  /// motor de recurrencias/cuota de manejo no corría ni `todayProvider` se
  /// invalidaba — una regla que vencía el día 1 (arriendo, nómina) no se
  /// registraba hasta el próximo resume (auditoría final L22). Al disparar,
  /// refresca (no-op si el mes no cambió), barre recurrencias y reprograma.
  void _scheduleMonthRollover() {
    _monthRolloverTimer?.cancel();
    final now = DateTime.now();
    final nextMidnight =
        DateTime(now.year, now.month, now.day + 1).add(const Duration(seconds: 1));
    _monthRolloverTimer = Timer(nextMidnight.difference(now), () {
      _refreshCurrentMonth();
      _refreshRecurring();
      _scheduleMonthRollover();
    });
  }

  /// Al volver a primer plano (o al cruzar el fin de mes), si cambió el mes,
  /// refresca "este mes" en TODA la app, no solo en el Dashboard: Movimientos,
  /// Presupuesto y Reportes que estuvieran en "este mes" (sin que el usuario
  /// navegara) saltan al mes nuevo, junto con el ingreso/DTI derivado y las
  /// tasas de referencia, que anclaban su fecha al construirse (N10, N46).
  void _refreshCurrentMonth() {
    final now = DateTime.now();
    final thisMonth = DateTime(now.year, now.month);
    if (ref.read(currentMonthProvider) != thisMonth) {
      ref.invalidate(currentMonthProvider);
      ref.read(selectedMonthProvider.notifier).syncToCurrentMonthIfAuto();
      ref.read(budgetMonthProvider.notifier).syncToCurrentMonthIfAuto();
      ref.read(reportMonthProvider.notifier).syncToCurrentMonthIfAuto();
      // Estos calculan su "ahora" con DateTime.now() / fijan la fecha de vigencia
      // al construir el stream, así que invalidar currentMonthProvider no basta:
      // los reconstruimos para que el DTI/ingreso y la usura/UVT no queden
      // anclados a la ventana del mes viejo (N10, N46).
      ref.invalidate(derivedMonthlyIncomeProvider);
      ref.invalidate(monthlyFlowProvider);
      // Ancla DateTime.now() al construir (ventana de 3 meses de necesidades):
      // sin esto, tras cruzar el mes el fondo seguiría con la ventana vieja.
      ref.invalidate(emergencyFundProvider);
      // Igual: el horizonte/aporte sugerido de las metas usa DateTime.now().
      ref.invalidate(goalsWithProgressProvider);
      ref.invalidate(usuraConsumoProvider);
      ref.invalidate(usuraBajoMontoProvider);
      ref.invalidate(uvtProvider);
      // Graba el snapshot de patrimonio del MES NUEVO (N36/N37 Etapa 4). El
      // listener de HomeShell solo dispara cuando el patrimonio CAMBIA, así que un
      // rollover sin movimientos dejaría el mes nuevo sin punto; aquí lo creamos al
      // cruzar el mes. Accesorio: si la escritura falla, no debe afectar la app.
      final nw = ref.read(recordableNetWorthProvider);
      if (nw != null) {
        ref
            .read(netWorthRepositoryProvider)
            .recordSnapshot(DateTime.now(), nw)
            .catchError((_) {});
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final accountsAsync = ref.watch(accountsProvider);
    final tutKeys = ref.watch(tutorialKeysProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Inicio'),
        actions: [
          IconButton(
            key: tutKeys.reportsButton,
            tooltip: 'Reportes',
            icon: const Icon(Icons.bar_chart_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const ReportsScreen()),
            ),
          ),
          IconButton(
            key: tutKeys.settingsButton,
            tooltip: 'Ajustes',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => SettingsScreen.open(context),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: tutKeys.addMovimiento,
        // heroTag único: las 5 pestañas viven a la vez en el IndexedStack del
        // HomeShell, así que sus FABs coexisten. Sin tags distintos, al hacer
        // push de cualquier pantalla (Reportes, Ajustes, Pagos fijos) la
        // transición lanza "multiple heroes share the same tag".
        heroTag: 'dashboardFab',
        onPressed: () => TransactionEntrySheet.show(context),
        icon: const Icon(Icons.add),
        label: const Text('Movimiento'),
      ),
      body: accountsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => const FriendlyErrorView(),
        data: (accounts) {
          final accountsTotal = ref.watch(accountsBalanceProvider);
          final totalDebt = ref.watch(totalDebtProvider);
          final month = ref.watch(currentMonthProvider);
          final summary = ref.watch(currentMonthSummaryProvider);
          // ¿El resumen del mes aún carga? (arranque frío: las cuentas resuelven
          // antes que las transacciones). Para no pintar un falso "sin
          // movimientos" en el hero (N34).
          final summaryLoading =
              ref.watch(currentMonthTransactionsProvider).isLoading;
          final budgetHighlight = ref.watch(budgetHighlightProvider);
          final debtSummary = ref.watch(debtSummaryProvider);
          final recurringHighlight = ref.watch(recurringHighlightProvider);
          final recent =
              ref.watch(recentTransactionsProvider).value ??
              const <TransactionView>[];

          return ListView(
            controller: tutKeys.dashboardScroll,
            // Con el cache por defecto (~250px), en pantallas cortas o con
            // fuente grande las tarjetas de abajo (fondo, metas, pagos fijos)
            // no se construían y el tour Completo se saltaba sus pasos
            // (auditoría final L25). Son ~9 tarjetas livianas: montarlas todas
            // siempre cuesta poco y de paso quita la trampa de los widget
            // tests con viewport corto (CONCERNS).
            cacheExtent: 3000,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              BalanceHero(
                key: tutKeys.balanceHero,
                accounts: accountsTotal,
                debt: totalDebt,
                month: summary,
                loading: summaryLoading,
                balanceLoading: !ref.watch(totalBalanceReadyProvider),
              ),
              const SizedBox(height: 12),
              // Onboarding guiado con datos REALES: solo aparece mientras
              // falte alguno de los 3 primeros pasos (se despide sola).
              FirstStepsCard(key: tutKeys.firstSteps),
              MonthFlowCard(key: tutKeys.monthFlow, month: month, summary: summary),
              const SizedBox(height: 12),
              BucketsSummaryCard(
                key: tutKeys.buckets,
                month: month,
                onSeeAll: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const ReportsScreen()),
                ),
              ),
              const SizedBox(height: 12),
              EmergencyFundCard(
                key: tutKeys.emergencyFund,
                onSeeAll: () => EmergencyFundScreen.open(context),
              ),
              const SizedBox(height: 12),
              GoalsSummaryCard(
                key: tutKeys.goals,
                onSeeAll: () => GoalsScreen.open(context),
              ),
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
              // Siempre presente (aun sin reglas): es descubrible y sirve de
              // ancla al tour. Su "Ver" abre la pantalla full-screen (no es tab).
              RecurringSummaryCard(
                key: tutKeys.recurrences,
                highlight: recurringHighlight,
                onSeeAll: () => RecurringRulesScreen.open(context),
              ),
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
