import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/database_provider.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/core/database/tables/informal_debts_table.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/debts/data/credit_payments_repository.dart';
import 'package:guaca/features/debts/data/credit_repository.dart';
import 'package:guaca/features/debts/data/financial_parameters_repository.dart';
import 'package:guaca/features/debts/data/informal_debt_repository.dart';
import 'package:guaca/features/debts/data/informal_debt_view.dart';
import 'package:guaca/features/debts/data/installment_repository.dart';
import 'package:guaca/features/debts/domain/dti.dart';
import 'package:guaca/features/debts/domain/installment_plan.dart';
import 'package:guaca/features/debts/domain/payoff_strategy.dart';
import 'package:guaca/features/debts/presentation/debt_format.dart';
import 'package:guaca/features/settings/data/settings_repository.dart';
import 'package:guaca/features/transactions/domain/month_summary.dart';
import 'package:guaca/features/transactions/presentation/transaction_providers.dart';

final creditRepositoryProvider = Provider<CreditRepository>((ref) {
  return CreditRepository(ref.watch(databaseProvider));
});

final informalDebtRepositoryProvider = Provider<InformalDebtRepository>((ref) {
  return InformalDebtRepository(ref.watch(databaseProvider));
});

final installmentRepositoryProvider = Provider<InstallmentRepository>((ref) {
  return InstallmentRepository(ref.watch(databaseProvider));
});

final creditPaymentsRepositoryProvider = Provider<CreditPaymentsRepository>((
  ref,
) {
  return CreditPaymentsRepository(ref.watch(databaseProvider));
});

/// Pagos recibidos por UN crédito (más recientes primero), con su desglose
/// capital/interés y la cuenta de origen. `autoDispose`: solo lo usa la
/// pantalla "Ver pagos" mientras está abierta. Reactivo.
final creditPaymentsProvider = StreamProvider.autoDispose
    .family<List<CreditPaymentView>, int>((ref, creditId) {
      return ref
          .watch(creditPaymentsRepositoryProvider)
          .watchPaymentsFor(creditId);
    });

/// Compras a cuotas activas (no saldadas) de todas las tarjetas. Reactivo. Las
/// usa "Tu dinero" (restan del patrimonio), el cupo (lo ocupan) y el simulador.
final installmentPurchasesProvider = StreamProvider<List<InstallmentPurchase>>((
  ref,
) {
  return ref.watch(installmentRepositoryProvider).watchActivePlans();
});

/// Compras a cuotas activas de UNA tarjeta. La usa el tile de la tarjeta para
/// mostrar la sección "Compras a cuotas" y calcular el cupo ocupado por planes.
final installmentPlansForCreditProvider =
    StreamProvider.family<List<InstallmentPurchase>, int>((ref, creditId) {
      return ref
          .watch(installmentRepositoryProvider)
          .watchPlansForCredit(creditId);
    });

final financialParametersRepositoryProvider =
    Provider<FinancialParametersRepository>((ref) {
      return FinancialParametersRepository(ref.watch(databaseProvider));
    });

/// Créditos formales activos. Reactivo.
final creditsProvider = StreamProvider<List<Credit>>((ref) {
  return ref.watch(creditRepositoryProvider).watchActiveCredits();
});

/// TODOS los créditos (incluidos los saldados). Para resolver la fuente de un
/// pago fijo con tarjeta: una tarjeta saldada sigue existiendo y es usable
/// (un consumo nuevo reabre deuda) — buscarla solo entre las activas la
/// marcaría en falso como "eliminada".
final allCreditsProvider = StreamProvider<List<Credit>>((ref) {
  return ref.watch(creditRepositoryProvider).watchAllCredits();
});

/// Solo las **tarjetas de crédito** activas (no préstamos): el selector de
/// movimientos las ofrece como lado para comprar con tarjeta o pagar la tarjeta.
final activeCreditCardsProvider = Provider<List<Credit>>((ref) {
  final credits = ref.watch(creditsProvider).value ?? const <Credit>[];
  return [
    for (final c in credits)
      if (c.type == CreditType.creditCard) c,
  ];
});

/// Usura de consumo vigente hoy (fracción E.A.). Para las alertas de tasa.
final usuraConsumoProvider = StreamProvider<double?>((ref) {
  return ref
      .watch(financialParametersRepositoryProvider)
      .watchValueFor('usura.consumo');
});

/// Usura de crédito de bajo monto vigente hoy (fracción E.A.). Es un techo más
/// alto que el de consumo; aplica a los créditos marcados como bajo monto.
final usuraBajoMontoProvider = StreamProvider<double?>((ref) {
  return ref
      .watch(financialParametersRepositoryProvider)
      .watchValueFor('usura.bajo_monto');
});

/// Tasa del 4×1000 (GMF) vigente hoy (fracción, 0.004 = 0,4%). Para el cálculo
/// del 4×1000 en transferencias/retiros y su edición en Ajustes.
final gmfRateProvider = StreamProvider<double?>((ref) {
  return ref
      .watch(financialParametersRepositoryProvider)
      .watchValueFor('gmf.rate');
});

/// Créditos saldados (historial).
final settledCreditsProvider = StreamProvider<List<Credit>>((ref) {
  return ref.watch(creditRepositoryProvider).watchSettledCredits();
});

/// Deudas informales saldadas (historial).
final settledInformalDebtsProvider = StreamProvider<List<InformalDebt>>((ref) {
  return ref.watch(informalDebtRepositoryProvider).watchSettledDebts();
});

/// ¿Hay alguna deuda saldada? (para mostrar el acceso al historial).
final hasSettledDebtsProvider = Provider<bool>((ref) {
  final credits = ref.watch(settledCreditsProvider).value ?? const [];
  final informal = ref.watch(settledInformalDebtsProvider).value ?? const [];
  return credits.isNotEmpty || informal.isNotEmpty;
});

final _activeInformalDebtsProvider = StreamProvider<List<InformalDebt>>((ref) {
  return ref.watch(informalDebtRepositoryProvider).watchActiveDebts();
});

final _informalEntriesProvider = StreamProvider<List<InformalDebtEntry>>((ref) {
  return ref.watch(informalDebtRepositoryProvider).watchAllEntries();
});

/// Deudas informales activas con su saldo derivado (suma de movimientos).
/// Combina los dos streams y propaga loading/error de cualquiera.
final informalDebtsProvider = Provider<AsyncValue<List<InformalDebtView>>>((
  ref,
) {
  final debtsAsync = ref.watch(_activeInformalDebtsProvider);
  final entriesAsync = ref.watch(_informalEntriesProvider);

  return debtsAsync.when(
    loading: () => const AsyncValue.loading(),
    error: AsyncValue.error,
    data: (debts) => entriesAsync.when(
      loading: () => const AsyncValue.loading(),
      error: AsyncValue.error,
      data: (entries) {
        final balanceByDebt = <int, int>{};
        for (final e in entries) {
          balanceByDebt.update(
            e.debtId,
            (a) => a + e.amount,
            ifAbsent: () => e.amount,
          );
        }
        return AsyncValue.data([
          for (final d in debts)
            InformalDebtView(debt: d, balance: balanceByDebt[d.id] ?? 0),
        ]);
      },
    ),
  );
});

// ---------------------------------------------------------------------------
// Fase 5c: motor de salida de deudas (estrategias, DTI, resumen).
// ---------------------------------------------------------------------------

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  return SettingsRepository(ref.watch(databaseProvider));
});

/// Ingreso mensual fijado a mano por el usuario (sobrescribe al derivado).
/// `null` si no lo ha fijado.
final manualMonthlyIncomeProvider = StreamProvider<int?>((ref) {
  return ref.watch(settingsRepositoryProvider).watchManualMonthlyIncome();
});

/// Ingreso mensual **derivado** de los movimientos: promedio de los ingresos de
/// los últimos 3 meses calendario, contando solo los meses que tuvieron ingreso.
///
/// Así un mes en curso sin sueldo todavía no baja el promedio, y un usuario nuevo
/// con un solo mes de ingresos igual ve un número. `null` si no hay ningún
/// ingreso registrado en la ventana (la UI invita a fijarlo a mano).
final derivedMonthlyIncomeProvider = Provider<int?>((ref) {
  final now = DateTime.now();
  final anchor = DateTime(now.year, now.month);
  // Cronológico: [hace 2 meses, mes pasado, mes en curso].
  final chrono = [
    DateTime(anchor.year, anchor.month - 2),
    DateTime(anchor.year, anchor.month - 1),
    anchor,
  ];
  final incomes = [
    for (final m in chrono)
      MonthSummary.fromViews(
        ref.watch(monthTransactionsProvider(m)).value ?? const [],
      ).income.pesos,
  ];

  // Primer mes (más antiguo) con ingreso: antes de eso el usuario no tenía
  // actividad, así que no penalizamos con ceros previos a su historial.
  var firstIdx = -1;
  for (var i = 0; i < incomes.length; i++) {
    if (incomes[i] > 0) {
      firstIdx = i;
      break;
    }
  }
  if (firstIdx == -1) return null; // sin ningún ingreso en la ventana

  // El mes en curso (índice 2) solo cuenta si ya tuvo ingreso (está incompleto);
  // los meses pasados completos SÍ cuentan aunque hayan sido $0 (eso representa
  // bien un ingreso irregular y evita inflar el promedio dividiendo por 1).
  final lastIdx = incomes[2] > 0 ? 2 : 1;
  final end = lastIdx < firstIdx ? firstIdx : lastIdx;

  var sum = 0;
  var count = 0;
  for (var i = firstIdx; i <= end; i++) {
    sum += incomes[i];
    count++;
  }
  return count == 0 ? null : (sum / count).round();
});

/// Ingreso mensual efectivo y de dónde viene (manual o derivado). `amount` es
/// `null` cuando no se conoce por ninguna vía.
class IncomeInfo {
  final int? amount; // pesos
  final bool isManual;
  const IncomeInfo({required this.amount, required this.isManual});
}

/// Regla del ingreso "híbrido": el manual (si se fijó y es > 0) manda; si no,
/// se usa el derivado de los movimientos. Función pura para poder probarla.
IncomeInfo resolveIncome({required int? manual, required int? derived}) {
  if (manual != null && manual > 0) {
    return IncomeInfo(amount: manual, isManual: true);
  }
  return IncomeInfo(amount: derived, isManual: false);
}

final monthlyIncomeProvider = Provider<IncomeInfo>((ref) {
  return resolveIncome(
    manual: ref.watch(manualMonthlyIncomeProvider).value,
    derived: ref.watch(derivedMonthlyIncomeProvider),
  );
});

/// Los "mandos" del plan de salida de deudas: pago extra mensual, abono único y
/// estrategia. Es un provider COMPARTIDO (no estado local de la pantalla) para
/// que el burndown de Reportes refleje el mismo plan que el usuario armó en la
/// pantalla "Plan" (antes Reportes mostraba siempre avalancha con extra 0, y
/// daba una fecha "libre de deudas" distinta — hallazgo H8).
class PlanSettings {
  final int extra; // pago extra mensual (pesos)
  final int lumpSum; // abono único simulado (pesos)
  final PayoffStrategy strategy;
  final int targetMonths; // plazo deseado para el what-if fecha→pago

  const PlanSettings({
    this.extra = 0,
    this.lumpSum = 0,
    this.strategy = PayoffStrategy.avalanche,
    this.targetMonths = 12,
  });

  PlanSettings copyWith({
    int? extra,
    int? lumpSum,
    PayoffStrategy? strategy,
    int? targetMonths,
  }) => PlanSettings(
    extra: extra ?? this.extra,
    lumpSum: lumpSum ?? this.lumpSum,
    strategy: strategy ?? this.strategy,
    targetMonths: targetMonths ?? this.targetMonths,
  );
}

class PlanSettingsNotifier extends Notifier<PlanSettings> {
  @override
  PlanSettings build() => const PlanSettings();

  void setExtra(int v) => state = state.copyWith(extra: v);
  void setLump(int v) => state = state.copyWith(lumpSum: v);
  void setStrategy(PayoffStrategy s) => state = state.copyWith(strategy: s);
  void setTargetMonths(int m) => state = state.copyWith(targetMonths: m);
}

final planSettingsProvider =
    NotifierProvider<PlanSettingsNotifier, PlanSettings>(
      PlanSettingsNotifier.new,
    );

/// Las deudas que el usuario **debe**, mapeadas al modelo del simulador: créditos
/// formales (saldo > 0) + deudas informales que YO debo (`iOweThem`, saldo > 0).
/// Las informales por cobrar (`theyOweMe`) NO entran: son un activo, no deuda.
///
/// Colapsa loading/error de los streams a lista vacía a propósito: el único
/// punto de entrada al plan es DebtsScreen, que ya espera la carga (y muestra
/// su propio error) antes de habilitar el botón "Plan".
final planDebtsProvider = Provider<List<PlanDebt>>((ref) {
  return buildPlanDebts(
    credits: ref.watch(creditsProvider).value ?? const <Credit>[],
    plans:
        ref.watch(installmentPurchasesProvider).value ??
        const <InstallmentPurchase>[],
    informal:
        ref.watch(informalDebtsProvider).value ?? const <InformalDebtView>[],
  );
});

/// Construye las deudas del simulador (puro, para poder probarlo sin streams):
/// el saldo **rotativo** de cada crédito (si debe algo), **una mini-deuda por cada
/// compra a cuotas activa** (su cuota entra al DTI y su pendiente al total; el
/// simulador la salda en su plazo) y las informales que YO debo.
List<PlanDebt> buildPlanDebts({
  required List<Credit> credits,
  required List<InstallmentPurchase> plans,
  required List<InformalDebtView> informal,
}) {
  // Nombre de cada tarjeta, para decorar el nombre de sus planes ("Visa · Nevera").
  final cardName = {for (final c in credits) c.id: c.name};
  return [
    for (final c in credits)
      if (c.currentBalance > 0) planDebtFromCredit(c),
    for (final p in plans)
      if (!isInstallmentComplete(p))
        planDebtFromInstallment(p, cardName: cardName[p.creditId]),
    for (final v in informal)
      if (v.debt.type == InformalDebtType.iOweThem && v.balance > 0)
        planDebtFromInformal(v),
  ];
}

/// Estado del DTI (cuota/ingreso). `null` si no se conoce el ingreso: ahí la UI
/// invita a registrar ingresos o a fijarlo a mano, en vez de mostrar un 0 falso.
final dtiStatusProvider = Provider<DtiStatus?>((ref) {
  final income = ref.watch(monthlyIncomeProvider);
  final amount = income.amount;
  if (amount == null || amount <= 0) return null;
  final debts = ref.watch(planDebtsProvider);
  // El mínimo de cada deuda + la cuota de manejo de cada tarjeta (obligación
  // mensual fija, aunque la tarjeta esté en $0). No se mete en `minimumNow`/
  // `PlanDebt` para no contaminar el simulador de pago de deudas (la cuota no es
  // capital a amortizar, es un costo recurrente). Nota: el mes que la cuota se
  // cobra, sube el rotativo y por ende su %-mínimo en ~`%·cuota` (un eco pequeño,
  // acotado); es aceptable —ya cobrada, la cuota ES rotativo y su mínimo se debe—.
  final credits = ref.watch(creditsProvider).value ?? const <Credit>[];
  final payments =
      debts.fold<int>(0, (a, d) => a + d.minimumNow) +
      totalMonthlyCardFees(credits);
  return DtiStatus(
    monthlyDebtPayments: Money(payments),
    monthlyIncome: Money(amount),
    incomeIsManual: income.isManual,
  );
});

/// Resumen de deudas para el Dashboard: total que debo, cuántas, y el DTI.
/// `null` si no hay deudas (entonces no mostramos la tarjeta).
class DebtSummary {
  final Money totalOwed;
  final int debtCount;
  final DtiStatus? dti;
  const DebtSummary({
    required this.totalOwed,
    required this.debtCount,
    required this.dti,
  });
}

final debtSummaryProvider = Provider<DebtSummary?>((ref) {
  final debts = ref.watch(planDebtsProvider);
  if (debts.isEmpty) return null;
  final total = debts.fold<int>(0, (a, d) => a + d.balance);
  return DebtSummary(
    totalOwed: Money(total),
    debtCount: debts.length,
    dti: ref.watch(dtiStatusProvider),
  );
});
