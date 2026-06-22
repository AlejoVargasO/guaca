import 'dart:math';

import 'package:guaca/core/money/money.dart';

/// Regla del pago mínimo mensual de una deuda **dentro del simulador**. Se
/// recalcula cada mes con el saldo de ese mes, porque en algunos tipos el mínimo
/// depende del saldo (tarjeta) o del interés del mes (gota a gota).
sealed class MinPaymentSpec {
  const MinPaymentSpec();

  /// Mínimo exigible este mes para un [balance] dado y el [interest] del mes.
  int minimumFor(int balance, int interest);
}

/// Cuota fija (préstamo de sistema francés): el mismo valor todos los meses.
class FixedInstallmentMin extends MinPaymentSpec {
  final int installment;
  const FixedInstallmentMin(this.installment);
  @override
  int minimumFor(int balance, int interest) => installment;
}

/// Porcentaje del saldo con piso (tarjeta de crédito): `max(piso, %·saldo)`.
/// Un mínimo fijo en pesos se modela con [percent] = 0 y [floor] = ese valor.
class PercentOfBalanceMin extends MinPaymentSpec {
  final double percent; // fracción del saldo, p. ej. 0.04 = 4%
  final int floor; // piso en pesos
  const PercentOfBalanceMin({required this.percent, required this.floor});
  @override
  int minimumFor(int balance, int interest) =>
      max(floor, (balance * percent).round());
}

/// Solo intereses (gota a gota / tarjeta sin mínimo configurado): el "mínimo
/// para no crecer". Pagar menos que esto hace que el saldo suba — la trampa.
class InterestOnlyMin extends MinPaymentSpec {
  const InterestOnlyMin();
  @override
  int minimumFor(int balance, int interest) => interest;
}

/// Sin mínimo (fiado / familiar sin interés): no hay cuota obligada; la deuda
/// solo baja con lo que se le destine por encima del mínimo (el "extra").
class NoMinimum extends MinPaymentSpec {
  const NoMinimum();
  @override
  int minimumFor(int balance, int interest) => 0;
}

/// Una deuda tal como la consume el simulador: saldo, tasa **mensual compuesta**
/// (i_m, ya convertida desde la E.A.) y su regla de pago mínimo. [key] identifica
/// la deuda original ('credit:3', 'informal:5') para mapear el resultado.
class PlanDebt {
  final String key;
  final String name;
  final int balance; // pesos
  final double monthlyRate; // i_m compuesto (0 si no cobra interés)
  final MinPaymentSpec minSpec;

  const PlanDebt({
    required this.key,
    required this.name,
    required this.balance,
    required this.monthlyRate,
    required this.minSpec,
  });

  /// Interés del primer mes con el saldo actual (redondeado al peso).
  int get interestNow => (balance * monthlyRate).round();

  /// Obligación mensual hoy (cuota / mínimo / interés). Base del DTI.
  int get minimumNow => minSpec.minimumFor(balance, interestNow);
}

/// Estrategia de orden de ataque cuando hay varias deudas.
enum PayoffStrategy {
  /// Bola de nieve: ataca primero el **saldo más pequeño** (victorias rápidas;
  /// evidencia de mayor constancia — informe §3).
  snowball,

  /// Avalancha: ataca primero la **tasa más alta** (menos interés total).
  avalanche,
}

/// Resultado por deuda dentro de un plan.
class DebtPayoffResult {
  final String key;
  final String name;

  /// Mes (1-based) en que la deuda queda en 0. `0` si ya la salda el abono
  /// único del arranque; `null` si no se salda dentro del tope.
  final int? payoffMonth;

  /// Intereses pagados por esta deuda (capital pagado − saldo inicial).
  final int interestPaid;

  const DebtPayoffResult({
    required this.key,
    required this.name,
    required this.payoffMonth,
    required this.interestPaid,
  });
}

/// Resultado completo de simular una estrategia sobre el conjunto de deudas.
class StrategyPlan {
  final PayoffStrategy strategy;

  /// Mes (1-based) en que **todas** quedan saldadas. `null` si no se logra
  /// dentro del tope (deudas sin mínimo y sin extra, p. ej.).
  final int? totalMonths;

  final int totalInterest; // intereses totales pagados
  final int totalPaid; // capital + intereses (incluye el abono único)

  /// Presupuesto mensual comprometido: `Σ mínimos iniciales + extra`. Se mantiene
  /// constante; cuando una deuda se salda, su mínimo liberado pasa al resto
  /// (rollover automático).
  final int monthlyBudget;

  final List<DebtPayoffResult> perDebt;

  /// Saldo total adeudado al inicio (índice 0, ya con el abono único aplicado) y
  /// al cerrar cada mes. Termina en 0 si el plan es factible. Es la curva del
  /// **burndown** de deuda para los reportes (Fase 6).
  final List<int> balanceByMonth;

  /// `false` si se alcanzó el tope de meses sin saldar todo.
  final bool feasible;

  const StrategyPlan({
    required this.strategy,
    required this.totalMonths,
    required this.totalInterest,
    required this.totalPaid,
    required this.monthlyBudget,
    required this.perDebt,
    required this.balanceByMonth,
    required this.feasible,
  });
}

/// Techo de saldo activo total que delata una deuda en fuga (el interés se come
/// el abono). 10^16 pesos: inalcanzable por cualquier deuda real y muy por
/// debajo del máximo del int de 64 bits, así que corta antes de desbordar.
const int _runawayCeiling = 10000000000000000; // 10^16

/// Estado mutable de una deuda durante la simulación.
class _DebtState {
  final PlanDebt debt;
  int balance;
  int paid = 0; // capital + interés pagado a esta deuda
  int? payoffMonth;

  _DebtState(this.debt) : balance = debt.balance;

  bool get active => balance > 0;
}

/// Simula pagar el conjunto de deudas con una estrategia, presupuesto fijo y
/// rollover. Modelo clásico de "bola de nieve / avalancha":
///
///  - El presupuesto mensual = `Σ mínimos del mes 0 + extraPerMonth`, y se
///    mantiene CONSTANTE. Cada mes se paga el mínimo de cada deuda activa y todo
///    el sobrante se vuelca a la deuda objetivo (la primera según la estrategia);
///    si la liquida, el remanente cae a la siguiente en el mismo mes.
///  - Al saldar una deuda, su mínimo deja de exigirse → el sobrante crece solo:
///    eso es el **rollover**.
///
/// Reglas de dinero (igual que la amortización): el interés se redondea al peso
/// EN CADA MES (`round(saldo·i)`); los pagos se capan para que el saldo no quede
/// negativo (la última cuota de cada deuda absorbe el residuo). Así el interés
/// total = capital pagado − saldo inicial, exacto.
///
/// [lumpSum] es un abono único aplicado en el "mes 0" (antes de empezar), en
/// orden de estrategia: sirve para el what-if "abono único → impacto".
StrategyPlan simulatePayoffStrategy({
  required List<PlanDebt> debts,
  required PayoffStrategy strategy,
  int extraPerMonth = 0,
  int lumpSum = 0,
  int maxMonths = 1200,
}) {
  assert(extraPerMonth >= 0 && lumpSum >= 0 && maxMonths > 0);

  final initialPrincipal = debts.fold<int>(0, (a, d) => a + d.balance);
  final states = [for (final d in debts) _DebtState(d)];

  var totalPaid = 0;

  // Orden de prioridad entre las deudas activas, recalculado cada mes (la bola
  // de nieve sigue siempre el saldo más pequeño VIGENTE).
  List<_DebtState> priorityOrder(Iterable<_DebtState> actives) {
    final list = actives.toList();
    int cmp(_DebtState a, _DebtState b) {
      final r = switch (strategy) {
        // Saldo asc.; a igual saldo, primero la tasa más alta.
        PayoffStrategy.snowball =>
          a.balance != b.balance
              ? a.balance.compareTo(b.balance)
              : b.debt.monthlyRate.compareTo(a.debt.monthlyRate),
        // Tasa desc.; a igual tasa, primero el saldo más pequeño.
        PayoffStrategy.avalanche =>
          a.debt.monthlyRate != b.debt.monthlyRate
              ? b.debt.monthlyRate.compareTo(a.debt.monthlyRate)
              : a.balance.compareTo(b.balance),
      };
      // Desempate determinista por key (estable entre corridas).
      return r != 0 ? r : a.debt.key.compareTo(b.debt.key);
    }

    list.sort(cmp);
    return list;
  }

  // --- Mes 0: abono único, en orden de estrategia. ---
  if (lumpSum > 0) {
    var pool = lumpSum;
    for (final s in priorityOrder(states.where((s) => s.active))) {
      if (pool <= 0) break;
      final pay = min(pool, s.balance); // sin interés todavía (es "ahora")
      s.balance -= pay;
      s.paid += pay;
      pool -= pay;
      totalPaid += pay;
      if (s.balance == 0) s.payoffMonth = 0;
    }
  }

  // Presupuesto comprometido: mínimos del estado actual (post-abono) + extra.
  final monthlyBudget =
      states
          .where((s) => s.active)
          .fold<int>(0, (a, s) => a + s.debt.minimumNow) +
      extraPerMonth;

  // Curva de burndown: saldo total adeudado al inicio (post-abono) y al cerrar
  // cada mes. Alimenta el gráfico de la Fase 6.
  final balanceByMonth = <int>[states.fold<int>(0, (a, s) => a + s.balance)];

  var month = 0;
  while (states.any((s) => s.active) && month < maxMonths) {
    month++;

    // 1) Interés del mes y mínimo (capado a lo que se debe) por deuda activa.
    final actives = states.where((s) => s.active).toList();
    final interest = <_DebtState, int>{};
    final owed = <_DebtState, int>{}; // saldo + interés del mes
    final minCapped = <_DebtState, int>{};
    var required = 0;
    for (final s in actives) {
      final i = (s.balance * s.debt.monthlyRate).round();
      final due = s.balance + i;
      final m = min(s.debt.minSpec.minimumFor(s.balance, i), due);
      interest[s] = i;
      owed[s] = due;
      minCapped[s] = m;
      required += m;
    }

    // 2) Pagar el mínimo de cada deuda; lo que sobra del presupuesto es el extra.
    var pool = max(0, monthlyBudget - required);
    final remaining = <_DebtState, int>{}; // saldo+interés tras el mínimo
    for (final s in actives) {
      final due = owed[s]!;
      final m = minCapped[s]!;
      remaining[s] = due - m;
      s.paid += m;
      totalPaid += m;
    }

    // 3) Volcar el extra en orden de estrategia (cascada al liquidar el objetivo).
    if (pool > 0) {
      for (final s in priorityOrder(actives)) {
        if (pool <= 0) break;
        final pay = min(pool, remaining[s]!);
        if (pay <= 0) continue;
        remaining[s] = remaining[s]! - pay;
        s.paid += pay;
        totalPaid += pay;
        pool -= pay;
      }
    }

    // 4) Cerrar el mes: el saldo nuevo de cada deuda es lo que quedó por pagar.
    for (final s in actives) {
      s.balance = remaining[s]!;
      if (s.balance == 0 && s.payoffMonth == null) s.payoffMonth = month;
    }

    // Registrar el saldo total al cerrar el mes (curva de burndown).
    final totalBalance = states.fold<int>(0, (a, s) => a + s.balance);
    balanceByMonth.add(totalBalance);

    // 5) Guard anti-fuga (la "trampa" a nivel de plan): si para una deuda el
    //    mínimo no cubre el interés, su saldo NO baja y crece mes a mes. Sin
    //    tope desbordaría el int de 64 bits y daría un "se saldó" falso con
    //    intereses basura. Si el total adeudado activo supera un techo absurdo
    //    (10^16 pesos: ninguna deuda real llega ahí), el plan diverge → lo
    //    cortamos; quedará feasible=false y la UI mostrará "no se acaba a este
    //    ritmo". El techo está muy por debajo del máximo del int, y el saldo no
    //    puede saltar de bajo el techo a desbordar en un mes: la E.A. está
    //    acotada (maxAnnualEffectiveRate), así que el factor de crecimiento
    //    mensual 1+i es < ~600 (antes una tasa diaria patológica lo violaba y
    //    desbordaba el int64 dando un falso "se salda" con interés negativo, N40).
    if (totalBalance > _runawayCeiling) break;
  }

  final feasible = states.every((s) => !s.active);
  final perDebt = [
    for (final s in states)
      DebtPayoffResult(
        key: s.debt.key,
        name: s.debt.name,
        payoffMonth: s.payoffMonth,
        interestPaid: s.paid - s.debt.balance,
      ),
  ];

  return StrategyPlan(
    strategy: strategy,
    totalMonths: feasible ? month : null,
    totalInterest: totalPaid - initialPrincipal,
    totalPaid: totalPaid,
    monthlyBudget: monthlyBudget,
    perDebt: perDebt,
    balanceByMonth: balanceByMonth,
    feasible: feasible,
  );
}

/// Resultado de "pagar solo los mínimos" (sin extra, sin rollover): cada deuda
/// simulada por su cuenta. Es la línea base contra la que se compara un plan.
class MinimumOnlyBaseline {
  final int totalInterest;
  final int? totalMonths; // null si alguna deuda no se salda al mínimo
  final bool anyNeverPays;
  const MinimumOnlyBaseline({
    required this.totalInterest,
    required this.totalMonths,
    required this.anyNeverPays,
  });
}

/// Resultado de pagar UNA deuda con su mínimo REAL recalculado cada mes (sin
/// extra ni rollover). Para una tarjeta de % del saldo, el mínimo DECRECE con el
/// saldo, así que el presupuesto NO es constante: hay que recomputarlo mes a mes.
/// Por eso no se puede usar `simulatePayoffStrategy` (que fija el presupuesto en
/// el mínimo inicial y volcaría un "extra fantasma"): eso subestimaba ~2× los
/// meses/intereses y contradecía la pantalla de la trampa (hallazgo H7).
({int? months, int interest, bool never}) _payMinimumOnly(
  PlanDebt d, {
  int maxMonths = 1200,
}) {
  var saldo = d.balance;
  if (saldo <= 0) return (months: 0, interest: 0, never: false);
  final i = d.monthlyRate;
  final spec = d.minSpec;
  // Igual que en la trampa: una tarjeta cuyo % supera la tasa SÍ decrece; la
  // cola por redondeo en saldos diminutos se liquida en vez de marcar "nunca".
  final decreasing = spec is PercentOfBalanceMin && spec.percent > i;
  var totalInterest = 0;

  for (var mes = 1; mes <= maxMonths; mes++) {
    final interes = (saldo * i).round();
    final due = saldo + interes;
    var pago = spec.minimumFor(saldo, interes);
    if (decreasing && pago <= interes) pago = due;
    if (pago >= due) {
      totalInterest += interes;
      return (months: mes, interest: totalInterest, never: false);
    }
    if (pago <= interes) return (months: null, interest: 0, never: true);
    saldo = due - pago;
    totalInterest += interes;
  }
  return (months: null, interest: 0, never: true);
}

/// Simula cada deuda por separado pagando solo su mínimo (sin extra ni
/// rollover). Suma los intereses de las que sí se saldan y marca si ALGUNA no
/// se salda nunca (ahí el ahorro total no se define y la UI lo dice aparte).
MinimumOnlyBaseline minimumOnlyBaseline(List<PlanDebt> debts) {
  var interest = 0;
  var months = 0;
  var never = false;
  for (final d in debts) {
    final r = _payMinimumOnly(d);
    if (r.never) {
      never = true;
    } else {
      interest += r.interest;
      if (r.months! > months) months = r.months!;
    }
  }
  return MinimumOnlyBaseline(
    totalInterest: interest,
    totalMonths: never ? null : months,
    anyNeverPays: never,
  );
}

/// What-if **fecha → pago**: el extra mensual MÍNIMO para que el plan completo
/// quede saldado en a lo sumo [targetMonths] meses. Búsqueda binaria sobre el
/// extra (el motor no es invertible en forma cerrada por el redondeo y el
/// rollover). Devuelve `null` si ni pagándolo todo el primer mes se logra
/// (p. ej. [targetMonths] = 0) o no hay deudas.
Money? extraNeededForMonths({
  required List<PlanDebt> debts,
  required PayoffStrategy strategy,
  required int targetMonths,
}) {
  if (debts.isEmpty || targetMonths < 1) return null;

  bool achievable(int extra) {
    final plan = simulatePayoffStrategy(
      debts: debts,
      strategy: strategy,
      extraPerMonth: extra,
      maxMonths: targetMonths, // si no termina en targetMonths, no es factible
    );
    return plan.feasible;
  }

  // Cota alta: pagar TODO el saldo en un mes siempre cabe en ≥1 mes.
  var hi = debts.fold<int>(0, (a, d) => a + d.balance);
  if (!achievable(hi)) return null; // targetMonths demasiado exigente
  if (achievable(0)) return Money.zero; // ya se logra sin extra

  var lo = 0;
  // Invariante: !achievable(lo), achievable(hi). Buscamos el menor extra factible.
  while (hi - lo > 1) {
    final mid = lo + (hi - lo) ~/ 2;
    if (achievable(mid)) {
      hi = mid;
    } else {
      lo = mid;
    }
  }
  return Money(hi);
}
