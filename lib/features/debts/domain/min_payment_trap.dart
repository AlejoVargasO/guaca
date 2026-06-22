import 'dart:math';

import 'package:guaca/core/finance/rate_conversion.dart';
import 'package:guaca/core/money/money.dart';

/// Cómo se calcula el pago mínimo de una tarjeta: un porcentaje del saldo con un
/// piso en pesos. Es el patrón colombiano ("1–2% del saldo, mínimo $X"). Si solo
/// hay piso fijo, pasar [percent] = 0; si solo hay porcentaje, pasar
/// [floor] = Money.zero.
class MinimumPaymentRule {
  final double percent; // fracción del saldo, p. ej. 0.04 = 4%
  final Money floor; // piso en pesos

  const MinimumPaymentRule({required this.percent, required this.floor});

  /// Pago mínimo para un saldo dado, redondeado al peso.
  int forBalance(int balance) => max(floor.pesos, (balance * percent).round());
}

/// Resultado de simular un plan de pago de tarjeta.
class PayoffOutcome {
  /// Meses hasta saldar. `null` si la deuda nunca se paga (trampa total).
  final int? months;
  final Money totalInterest;
  final Money totalPaid;

  /// `true` cuando el pago no cubre ni el interés: el saldo no baja (o crece) y
  /// la deuda es matemáticamente impagable con ese pago. La pantalla estelar
  /// ("la trampa del pago mínimo").
  final bool neverPaysOff;

  const PayoffOutcome({
    required this.months,
    required this.totalInterest,
    required this.totalPaid,
    required this.neverPaysOff,
  });
}

/// Simula pagar una tarjeta aplicando el pago mínimo (más un [extra] fijo
/// opcional para la comparativa "pagar +X"). Detecta el caso en que el mínimo no
/// cubre el interés y reporta `neverPaysOff` en vez de iterar para siempre.
///
/// [maxMonths] es un tope de seguridad (100 años): si se alcanza, asumimos que
/// la deuda es inviable en la práctica y reportamos `neverPaysOff`.
PayoffOutcome simulateMinimumPayment({
  required Money balance,
  required double annualEffectiveRate,
  required MinimumPaymentRule rule,
  Money extra = Money.zero,
  int maxMonths = 1200,
}) {
  final i = eaToMonthly(annualEffectiveRate);
  var saldo = balance.pesos;
  var totalInteres = 0;
  var totalPagado = 0;

  for (var mes = 1; mes <= maxMonths; mes++) {
    final interes = (saldo * i).round();
    var pago = rule.forBalance(saldo) + extra.pesos;

    // ¿Este pago ya liquida (capital + interés del mes)? Cobramos solo lo justo.
    if (pago >= saldo + interes) {
      pago = saldo + interes;
      totalInteres += interes;
      totalPagado += pago;
      return PayoffOutcome(
        months: mes,
        totalInterest: Money(totalInteres),
        totalPaid: Money(totalPagado),
        neverPaysOff: false,
      );
    }

    // El pago no cubre ni el interés → el capital no baja: trampa total.
    if (pago <= interes) {
      return const PayoffOutcome(
        months: null,
        totalInterest: Money.zero,
        totalPaid: Money.zero,
        neverPaysOff: true,
      );
    }

    saldo = saldo + interes - pago;
    totalInteres += interes;
    totalPagado += pago;
  }

  // Llegamos al tope: a efectos prácticos, inviable.
  return PayoffOutcome(
    months: null,
    totalInterest: Money(totalInteres),
    totalPaid: Money(totalPagado),
    neverPaysOff: true,
  );
}
