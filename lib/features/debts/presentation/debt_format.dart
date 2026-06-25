import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/core/database/tables/informal_debts_table.dart';
import 'package:guaca/core/finance/amortization.dart';
import 'package:guaca/core/finance/rate_conversion.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/theme/app_colors.dart';
import 'package:guaca/features/debts/data/informal_debt_view.dart';
import 'package:guaca/features/debts/domain/credit_utilization.dart';
import 'package:guaca/features/debts/domain/dti.dart';
import 'package:guaca/features/debts/domain/installment_plan.dart';
import 'package:guaca/features/debts/domain/min_payment_trap.dart';
import 'package:guaca/features/debts/domain/payoff_strategy.dart';
import 'package:guaca/features/debts/domain/usura_status.dart';

/// Color/ícono/texto del nivel de usura. El color va en elementos no textuales
/// (ícono/chips) y se ajusta al brillo del tema (contraste AA); el texto del
/// nivel garantiza que no dependemos solo del color (informe §93).
extension UsuraLevelX on UsuraLevel {
  Color colorFor(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    return switch (this) {
      UsuraLevel.ok => dark ? const Color(0xFF81C784) : AppColors.income,
      UsuraLevel.near => dark ? AppColors.warning : const Color(0xFFC77800),
      UsuraLevel.over => dark ? const Color(0xFFEF9A9A) : AppColors.expense,
    };
  }

  IconData get icon => switch (this) {
    UsuraLevel.ok => Icons.verified_outlined,
    UsuraLevel.near => Icons.error_outline,
    UsuraLevel.over => Icons.report_problem_outlined,
  };

  String get label => switch (this) {
    UsuraLevel.ok => 'Tasa normal',
    UsuraLevel.near => 'Cerca de la usura',
    UsuraLevel.over => 'Supera la usura',
  };
}

/// Color, etiqueta y aviso del nivel de utilización del cupo. Mismo criterio de
/// accesibilidad que la usura/DTI: color en lo no textual + etiqueta de texto.
/// El aviso es calmado y pro-puntaje (Datacrédito), nunca culpabilizador.
extension CupoLevelX on CupoLevel {
  Color colorFor(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    return switch (this) {
      CupoLevel.low => dark ? const Color(0xFF81C784) : AppColors.income,
      CupoLevel.medium => dark ? AppColors.warning : const Color(0xFFC77800),
      CupoLevel.high => dark ? const Color(0xFFEF9A9A) : AppColors.expense,
    };
  }

  String get label => switch (this) {
    CupoLevel.low => 'Uso bajo',
    CupoLevel.medium => 'Uso medio',
    CupoLevel.high => 'Uso alto',
  };

  /// Aviso para mejorar el puntaje. Vacío cuando el uso ya es saludable.
  String get hint => switch (this) {
    CupoLevel.low => '',
    CupoLevel.medium => 'Mantenerlo bajo el 30% ayuda a tu puntaje.',
    CupoLevel.high =>
      'Usar más del 50% del cupo pesa en tu puntaje; baja el saldo antes del corte.',
  };
}

/// Formatea una tasa E.A. como "28,8% E.A.". Para tasas absurdas (gota a gota,
/// miles de %) usa enteros para no marear, y por encima de 100.000% lo capa con
/// un rango ("más de 100.000% E.A.") para que una tasa diaria descomunal no
/// produzca un número de 17 dígitos ilegible que rompa la tarjeta.
String formatEa(double ea) {
  final pct = ea * 100;
  if (pct >= 100000) return 'más de 100.000% E.A.';
  final digits = pct >= 1000 ? 0 : 1;
  return '${pct.toStringAsFixed(digits).replaceAll('.', ',')}% E.A.';
}

/// Mapea la frecuencia persistida de la deuda a la del motor de tasas.
RateFrequency rateFrequencyOf(InterestFrequency f) => switch (f) {
  InterestFrequency.daily => RateFrequency.diaria,
  InterestFrequency.weekly => RateFrequency.semanal,
  InterestFrequency.biweekly => RateFrequency.quincenal,
  InterestFrequency.monthly => RateFrequency.mensual,
};

/// E.A. equivalente de una deuda informal con interés (gota a gota). null si no
/// cobra interés.
double? informalEa(InformalDebt d) {
  if (!d.hasInterest || d.interestRate == null || d.interestFrequency == null) {
    return null;
  }
  return periodicToEa(d.interestRate!, rateFrequencyOf(d.interestFrequency!));
}

/// Regla de pago mínimo de una tarjeta a partir de sus campos. null si faltan o
/// son 0 (un mínimo de 0 no es una regla válida: equivaldría a "no se acaba").
/// Para el mínimo por %, usa el piso en pesos capturado (si lo hay).
MinimumPaymentRule? cardMinRule(Credit c) {
  final v = c.minPaymentValue;
  if (v == null || v <= 0) return null;
  return c.minPaymentType == MinPaymentType.fixedAmount
      ? MinimumPaymentRule(percent: 0, floor: Money(v.round()))
      : MinimumPaymentRule(percent: v, floor: Money(c.minPaymentFloor ?? 0));
}

/// El techo de usura que le aplica a un crédito según su modalidad: bajo monto
/// usa el techo (más alto) de bajo monto; lo demás, el de consumo. Evita marcar
/// como usurero un crédito de bajo monto legal (p. ej. 35% E.A.).
double? usuraCeilingFor(
  Credit c, {
  required double? consumo,
  required double? bajoMonto,
}) =>
    c.modality == CreditModality.bajoMonto ? bajoMonto : consumo;

/// Pago mensual de referencia del crédito: cuota francesa (préstamo) o pago
/// mínimo (tarjeta).
Money creditMonthlyPayment(Credit c) {
  if (c.type == CreditType.loan) {
    final term = c.termMonths ?? 1;
    final principal = c.principalOriginal ?? c.currentBalance;
    return frenchInstallment(
      principal: Money(principal),
      monthlyRate: eaToMonthly(c.tasaEa),
      installments: term,
    );
  }
  final rule = cardMinRule(c);
  return Money(rule?.forBalance(c.currentBalance) ?? 0);
}

/// Suma de las **cuotas de manejo** mensuales de las tarjetas activas. Es una
/// obligación mensual fija (el banco la cobra tengas o no saldo), así que entra
/// al numerador del DTI ADEMÁS del mínimo de cada deuda. A propósito NO toca el
/// saldo adeudado ni "Tu dinero": la cuota solo se vuelve deuda real cuando se
/// cobra como gasto (entonces sube el rotativo por su cuenta). Pura.
int totalMonthlyCardFees(Iterable<Credit> credits) {
  var sum = 0;
  for (final c in credits) {
    if (c.type == CreditType.creditCard) sum += c.cuotaManejo ?? 0;
  }
  return sum;
}

/// Para una tarjeta: simula pagar solo el mínimo (la "trampa"). null si no es
/// tarjeta o faltan datos.
PayoffOutcome? cardMinimumPayoff(Credit c) {
  if (c.type != CreditType.creditCard) return null;
  final rule = cardMinRule(c);
  if (rule == null) return null;
  return simulateMinimumPayment(
    balance: Money(c.currentBalance),
    annualEffectiveRate: c.tasaEa,
    rule: rule,
  );
}

/// Convierte un crédito formal en la deuda que entiende el simulador de
/// estrategias. Préstamo → cuota francesa fija; tarjeta → % del saldo con piso
/// (o solo intereses si no tiene mínimo configurado, para que no parezca gratis).
PlanDebt planDebtFromCredit(Credit c) {
  final i = eaToMonthly(c.tasaEa);
  if (c.type == CreditType.loan) {
    return PlanDebt(
      key: 'credit:${c.id}',
      name: c.name,
      balance: c.currentBalance,
      monthlyRate: i,
      minSpec: FixedInstallmentMin(creditMonthlyPayment(c).pesos),
    );
  }
  final rule = cardMinRule(c);
  return PlanDebt(
    key: 'credit:${c.id}',
    name: c.name,
    balance: c.currentBalance,
    monthlyRate: i,
    minSpec: rule == null
        ? const InterestOnlyMin()
        : PercentOfBalanceMin(percent: rule.percent, floor: rule.floor.pesos),
  );
}

/// Convierte una **compra a cuotas** en la deuda que entiende el simulador: el
/// pendiente como saldo, su tasa (0 en MSI) y el **mínimo = la próxima cuota**
/// (cuota fija; la última absorbe el residuo). Así el DTI suma las cuotas y el
/// burndown las salda en su plazo. [cardName] decora el nombre ("Visa · Nevera").
PlanDebt planDebtFromInstallment(InstallmentPurchase p, {String? cardName}) {
  return PlanDebt(
    key: 'installment:${p.id}',
    name: cardName == null ? p.description : '$cardName · ${p.description}',
    balance: remainingBalance(p).pesos,
    monthlyRate: eaToMonthly(p.tasaEa),
    minSpec: FixedInstallmentMin(nextInstallmentAmount(p).pesos),
  );
}

/// Convierte una deuda informal en deuda del simulador. Con interés (gota a
/// gota) el "mínimo" es el interés del mes (no crecer); sin interés (fiado /
/// familiar) no hay mínimo: solo baja con lo que se le destine.
PlanDebt planDebtFromInformal(InformalDebtView v) {
  final ea = informalEa(v.debt);
  return PlanDebt(
    key: 'informal:${v.debt.id}',
    name: v.debt.personName,
    balance: v.balance,
    monthlyRate: ea == null ? 0 : eaToMonthly(ea),
    minSpec: ea == null ? const NoMinimum() : const InterestOnlyMin(),
  );
}

/// Color/ícono/texto del nivel de DTI (semáforo cuota/ingreso). Mismo criterio
/// de accesibilidad que la usura y los presupuestos: color en lo no textual,
/// más ícono y etiqueta para no depender solo del color.
extension DtiLevelX on DtiLevel {
  Color colorFor(Brightness brightness) {
    final dark = brightness == Brightness.dark;
    return switch (this) {
      DtiLevel.healthy => dark ? const Color(0xFF81C784) : AppColors.income,
      DtiLevel.caution => dark ? AppColors.warning : const Color(0xFFC77800),
      DtiLevel.high => dark ? const Color(0xFFEF9A9A) : AppColors.expense,
    };
  }

  IconData get icon => switch (this) {
    DtiLevel.healthy => Icons.check_circle_outline,
    DtiLevel.caution => Icons.error_outline,
    DtiLevel.high => Icons.report_problem_outlined,
  };

  String get label => switch (this) {
    DtiLevel.healthy => 'Sano',
    DtiLevel.caution => 'Atención',
    DtiLevel.high => 'Alto',
  };
}

/// Etiqueta, descripción e ícono de cada estrategia, para las tarjetas del plan.
extension PayoffStrategyX on PayoffStrategy {
  String get label => switch (this) {
    PayoffStrategy.snowball => 'Bola de nieve',
    PayoffStrategy.avalanche => 'Avalancha',
  };

  String get tagline => switch (this) {
    PayoffStrategy.snowball => 'Salda primero la deuda más pequeña',
    PayoffStrategy.avalanche => 'Salda primero la tasa más alta',
  };

  IconData get icon => switch (this) {
    PayoffStrategy.snowball => Icons.ac_unit,
    PayoffStrategy.avalanche => Icons.trending_down,
  };
}

/// Formatea un número de meses como un plazo legible: "1 mes", "8 meses",
/// "1 año y 2 meses", "3 años".
String formatMonths(int months) {
  if (months <= 0) return 'ya';
  final years = months ~/ 12;
  final rem = months % 12;
  String mesesTxt(int m) => m == 1 ? '1 mes' : '$m meses';
  String aniosTxt(int y) => y == 1 ? '1 año' : '$y años';
  if (years == 0) return mesesTxt(rem);
  if (rem == 0) return aniosTxt(years);
  return '${aniosTxt(years)} y ${mesesTxt(rem)}';
}

/// La fecha "libre de deudas" a partir de hoy más [months] meses, en texto
/// colombiano: "junio de 2028". [now] se inyecta para poder probarlo.
String freeDateLabel(int months, {DateTime? now}) {
  final base = now ?? DateTime.now();
  final d = DateTime(base.year, base.month + months);
  return DateFormat('MMMM \'de\' y', 'es').format(d);
}
