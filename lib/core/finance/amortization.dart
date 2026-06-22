import 'dart:math' as math;

import 'package:guaca/core/finance/rate_conversion.dart';
import 'package:guaca/core/money/money.dart';

/// Una fila del calendario de amortización (un mes). Todo en pesos enteros.
class AmortizationRow {
  final int month; // 1..n
  final Money payment; // cuota del mes (la última puede diferir por el ajuste)
  final Money interest; // parte que se va en intereses
  final Money principal; // abono a capital
  final Money balance; // saldo DESPUÉS de pagar esta cuota

  const AmortizationRow({
    required this.month,
    required this.payment,
    required this.interest,
    required this.principal,
    required this.balance,
  });
}

/// Resultado completo de amortizar un préstamo de sistema francés (cuota fija).
class AmortizationPlan {
  final Money installment; // cuota fija "nominal" (antes del ajuste final)
  final List<AmortizationRow> schedule;
  final Money totalInterest;
  final Money totalPaid;

  const AmortizationPlan({
    required this.installment,
    required this.schedule,
    required this.totalInterest,
    required this.totalPaid,
  });
}

/// Calcula la cuota fija del sistema francés, redondeada al peso:
/// `PMT = P·i/(1−(1+i)^−n)`.
///
/// Si `i == 0` (préstamo familiar sin interés), reparte el capital en n cuotas
/// iguales. Se expone aparte porque la UI muestra "tu cuota" antes de la tabla.
Money frenchInstallment({
  required Money principal,
  required double monthlyRate,
  required int installments,
}) {
  assert(installments > 0);
  if (monthlyRate == 0) {
    return Money((principal.pesos / installments).round());
  }
  final i = monthlyRate;
  final pmt =
      principal.pesos * i / (1 - math.pow(1 + i, -installments).toDouble());
  return Money(pmt.round());
}

/// Construye el calendario mes a mes en enteros de pesos.
///
/// Regla de redondeo (única fuente de verdad para los golden tests):
///  - interés del mes = `round(saldo · i)` → redondeo al peso EN CADA PASO,
///    como en un extracto bancario.
///  - cuota = cuota fija; abono = cuota − interés.
///  - **última** cuota: abono = saldo restante, cuota = saldo + interés, para que
///    el saldo final sea EXACTAMENTE 0 (la última absorbe el residuo del
///    redondeo; puede diferir en unos pesos de las demás).
AmortizationPlan buildFrenchPlan({
  required Money principal,
  required double annualEffectiveRate, // E.A. como fracción (0.24 = 24%)
  required int installments,
}) {
  final i = eaToMonthly(annualEffectiveRate);
  final cuota = frenchInstallment(
    principal: principal,
    monthlyRate: i,
    installments: installments,
  );

  final rows = <AmortizationRow>[];
  var saldo = principal.pesos;
  var totalInteres = 0;
  var totalPagado = 0;

  for (var mes = 1; mes <= installments; mes++) {
    final interes = (saldo * i).round();
    int cuotaMes;
    int abono;
    if (mes == installments) {
      // La última liquida el saldo exacto: capital = lo que quede.
      abono = saldo;
      cuotaMes = saldo + interes;
    } else {
      cuotaMes = cuota.pesos;
      abono = cuotaMes - interes;
    }
    saldo -= abono;
    totalInteres += interes;
    totalPagado += cuotaMes;
    rows.add(AmortizationRow(
      month: mes,
      payment: Money(cuotaMes),
      interest: Money(interes),
      principal: Money(abono),
      balance: Money(saldo),
    ));
  }

  // Invariante: saldo final == 0 (lo garantiza el ajuste de la última cuota).
  assert(saldo == 0);
  return AmortizationPlan(
    installment: cuota,
    schedule: rows,
    totalInterest: Money(totalInteres),
    totalPaid: Money(totalPagado),
  );
}
