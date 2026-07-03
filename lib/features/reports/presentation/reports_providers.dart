import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/database_provider.dart';
import 'package:guaca/core/database/tables/informal_debts_table.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';
import 'package:guaca/features/debts/domain/payoff_strategy.dart';
import 'package:guaca/features/reports/data/net_worth_repository.dart';
import 'package:guaca/features/debts/domain/usura_status.dart';
import 'package:guaca/features/debts/presentation/debt_format.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:guaca/features/reports/domain/bucket_breakdown.dart';
import 'package:guaca/features/reports/domain/category_breakdown.dart';
import 'package:guaca/features/reports/domain/monthly_flow.dart';
import 'package:guaca/features/transactions/data/transaction_view.dart';
import 'package:guaca/features/transactions/domain/month_summary.dart';
import 'package:guaca/features/transactions/presentation/transaction_providers.dart';

/// Mes que mira el desglose de gastos del reporte. Propio (no el de Movimientos)
/// para navegarlo sin afectar otras pantallas. Empieza en el mes en curso.
class ReportMonth extends Notifier<DateTime> {
  bool _pinned = false;

  @override
  DateTime build() {
    final now = DateTime.now();
    return DateTime(now.year, now.month);
  }

  void previous() {
    state = DateTime(state.year, state.month - 1);
    _pinned = true;
  }

  /// Avanza un mes, sin pasar del mes en curso (en el futuro nunca hay gastos).
  void next() {
    final now = DateTime.now();
    final current = DateTime(now.year, now.month);
    final candidate = DateTime(state.year, state.month + 1);
    if (!candidate.isAfter(current)) {
      state = candidate;
      _pinned = candidate != current;
    }
  }

  /// Salta al mes en curso en resume si el usuario no había navegado a otro mes.
  void syncToCurrentMonthIfAuto() {
    if (_pinned) return;
    final now = DateTime.now();
    state = DateTime(now.year, now.month);
  }
}

final reportMonthProvider = NotifierProvider<ReportMonth, DateTime>(
  ReportMonth.new,
);

/// Desglose de gastos por categoría del mes del reporte. Reactivo; reusa el
/// stream del mes (cero queries nuevas) y preserva loading/error.
final categoryBreakdownProvider =
    Provider.autoDispose<AsyncValue<List<CategorySlice>>>((ref) {
      final month = ref.watch(reportMonthProvider);
      return ref
          .watch(monthTransactionsProvider(month))
          .whenData(expenseBreakdown);
    });

/// Preset 50/30/20 vs 70/20/10 elegido por el usuario (default 50/30/20).
final bucketPresetProvider = StreamProvider<BucketPreset>((ref) {
  return ref.watch(settingsRepositoryProvider).watchBucketPreset();
});

/// Reparto 50/30/20 de un mes. Reusa el stream del mes (cero queries nuevas).
/// El denominador del % es el ingreso del MISMO periodo: para el mes en curso, el
/// ingreso mensual estable (puede no haber llegado aún, igual que el DTI); para un
/// mes pasado, el ingreso REAL de ese mes (con respaldo al estimado si ese mes no
/// registró ingreso), para que numerador y denominador correspondan al mismo mes
/// al navegar el historial. Family por mes: Inicio (mes en curso) y Reportes (mes
/// navegado) comparten suscripción cuando miran el mismo mes.
final bucketReportProvider =
    Provider.autoDispose.family<AsyncValue<BucketReport>, DateTime>(
        (ref, month) {
  final preset =
      ref.watch(bucketPresetProvider).value ?? BucketPreset.fiftyThirtyTwenty;
  final stableIncome = ref.watch(monthlyIncomeProvider).amount;
  final now = DateTime.now();
  final isCurrentMonth = month.year == now.year && month.month == now.month;
  return ref.watch(monthTransactionsProvider(month)).whenData((views) {
    final int? income;
    if (isCurrentMonth) {
      income = stableIncome;
    } else {
      final realized = MonthSummary.fromViews(views).income.pesos;
      income = realized > 0 ? realized : stableIncome;
    }
    return computeBucketReport(views: views, income: income, preset: preset);
  });
});

/// Ventana (en meses) del gráfico de barras de flujo: 6 o 12. Propia de Reportes.
class BarsWindowMonths extends Notifier<int> {
  @override
  int build() => 6;
  void set(int months) => state = months;
}

final barsWindowProvider =
    NotifierProvider<BarsWindowMonths, int>(BarsWindowMonths.new);

/// Flujo (ingresos/gastos) de los últimos [months] meses, del más viejo al más
/// nuevo, para el gráfico de barras. Toma lo que haya cargado por mes (un mes
/// que aún carga aporta 0; los streams se calientan al instante en local-first).
final monthlyFlowProvider =
    Provider.autoDispose.family<List<MonthlyFlow>, int>((ref, months) {
  final now = DateTime.now();
  final anchor = DateTime(now.year, now.month);
  final monthsList = [
    for (var i = months - 1; i >= 0; i--)
      DateTime(anchor.year, anchor.month - i),
  ];
  final flows = <MonthlyFlow>[];
  for (final m in monthsList) {
    final views =
        ref.watch(monthTransactionsProvider(m)).value ??
        const <TransactionView>[];
    final summary = MonthSummary.fromViews(views);
    flows.add(
      MonthlyFlow(
        month: m,
        income: summary.income.pesos,
        expense: summary.expense.pesos,
      ),
    );
  }
  return flows;
});

/// ¿Algún mes de la ventana de barras sigue cargando? En ese primer frame las
/// barras saldrían en 0 (o un falso "sin movimientos") y parpadearían al llegar
/// los datos — mejor un placeholder de carga (cosmético diferido de Fase 6).
final monthlyFlowLoadingProvider =
    Provider.autoDispose.family<bool, int>((ref, months) {
  final now = DateTime.now();
  final anchor = DateTime(now.year, now.month);
  for (var i = months - 1; i >= 0; i--) {
    final m = DateTime(anchor.year, anchor.month - i);
    if (ref.watch(monthTransactionsProvider(m)).isLoading) return true;
  }
  return false;
});

/// Plan del que sale la curva de burndown de deuda. Refleja el plan **REAL
/// recurrente** que el usuario configuró en "Plan": el pago extra mensual y la
/// estrategia (extra + estrategia de planSettingsProvider). NO incluye el
/// `lumpSum`: ese es un mando de SIMULACIÓN ("¿y si das un abono único hoy?")
/// que el usuario no ha pagado; meterlo aquí mostraba en Reportes una deuda de
/// hoy y una fecha "libre de deudas" FALSAS, en contradicción con el Dashboard
/// (hallazgo N3, y elimina el burndown degenerado N31). `null` si no hay deudas.
final debtBurndownProvider = Provider<StrategyPlan?>((ref) {
  final debts = ref.watch(planDebtsProvider);
  if (debts.isEmpty) return null;
  final settings = ref.watch(planSettingsProvider);
  return simulatePayoffStrategy(
    debts: debts,
    strategy: settings.strategy,
    extraPerMonth: settings.extra,
    // lumpSum deliberadamente 0: el burndown es el plan recurrente, no el what-if.
  );
});

// `usuraBajoMontoProvider` vive en debt_providers.dart (canónico, junto a
// usuraConsumoProvider) y se reexporta vía ese import.

/// UVT vigente (pesos), para la tarjeta de tasas de referencia.
final uvtProvider = StreamProvider<double?>((ref) {
  return ref.watch(financialParametersRepositoryProvider).watchValueFor('uvt');
});

// ---------------------------------------------------------------------------
// Patrimonio neto en el tiempo (N36/N37 Etapa 4): snapshot mensual exacto.
// ---------------------------------------------------------------------------

final netWorthRepositoryProvider = Provider<NetWorthRepository>((ref) {
  return NetWorthRepository(ref.watch(databaseProvider));
});

/// El patrimonio neto actual (en pesos) **solo cuando** las fuentes ya cargaron
/// (cuentas + créditos + planes a cuotas); `null` mientras alguna carga, para que
/// el grabador no escriba un 0 transitorio. Reusa `totalBalanceOf` (la misma cuenta
/// honesta de "Tu dinero").
final recordableNetWorthProvider = Provider<int?>((ref) {
  final accounts = ref.watch(accountsProvider);
  final credits = ref.watch(creditsProvider);
  final plans = ref.watch(installmentPurchasesProvider);
  if (!accounts.hasValue || !credits.hasValue || !plans.hasValue) return null;
  return totalBalanceOf(accounts.value!, credits.value!, plans.value!).pesos;
});

/// Snapshots de patrimonio de los últimos 12 meses (cronológico), para el gráfico
/// de tendencia de Reportes. Reactivo.
final netWorthSnapshotsProvider =
    StreamProvider<List<NetWorthSnapshot>>((ref) {
  return ref.watch(netWorthRepositoryProvider).watchRecentSnapshots();
});

/// Cuántas de tus deudas superan la usura (créditos + gota a gota). Cada crédito
/// se compara contra el techo de SU modalidad (consumo vs bajo monto), para no
/// marcar como usurero un crédito de bajo monto legal. Concientización en pantalla.
final debtsOverUsuraProvider = Provider<int>((ref) {
  final consumo = ref.watch(usuraConsumoProvider).value;
  final bajoMonto = ref.watch(usuraBajoMontoProvider).value;
  final credits = ref.watch(creditsProvider).value ?? const [];
  final informal = ref.watch(informalDebtsProvider).value ?? const [];
  var count = 0;
  for (final c in credits) {
    if (c.currentBalance <= 0) continue; // ya saldado: no es deuda vigente
    final ceiling =
        usuraCeilingFor(c, consumo: consumo, bajoMonto: bajoMonto);
    if (ceiling != null && usuraLevelFor(c.tasaEa, ceiling) == UsuraLevel.over) {
      count++;
    }
  }
  for (final v in informal) {
    // Solo lo que YO debo y con saldo vigente (las "me deben" son un activo).
    if (v.debt.type != InformalDebtType.iOweThem || v.balance <= 0) continue;
    final ea = informalEa(v.debt);
    if (consumo != null &&
        ea != null &&
        usuraLevelFor(ea, consumo) == UsuraLevel.over) {
      count++;
    }
  }
  return count;
});
