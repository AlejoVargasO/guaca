import 'package:flutter/material.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/core/database/tables/informal_debts_table.dart';
import 'package:guaca/core/finance/amortization.dart';
import 'package:guaca/core/finance/rate_conversion.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/theme/app_colors.dart';
import 'package:guaca/features/debts/domain/min_payment_trap.dart';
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

/// Formatea una tasa E.A. como "28,8% E.A.". Para tasas absurdas (gota a gota,
/// miles de %) usa enteros para no marear.
String formatEa(double ea) {
  final pct = ea * 100;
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
MinimumPaymentRule? cardMinRule(Credit c) {
  final v = c.minPaymentValue;
  if (v == null || v <= 0) return null;
  return c.minPaymentType == MinPaymentType.fixedAmount
      ? MinimumPaymentRule(percent: 0, floor: Money(v.round()))
      : MinimumPaymentRule(percent: v, floor: Money.zero);
}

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
