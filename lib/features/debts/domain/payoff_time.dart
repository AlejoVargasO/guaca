import 'dart:math';

import 'package:guaca/core/finance/rate_conversion.dart';
import 'package:guaca/core/money/money.dart';

/// Estimación analítica de cuántos meses toma saldar un saldo [balance] con un
/// abono **fijo** [payment] mensual a tasa [annualEffectiveRate]:
/// `n = −ln(1 − S·i/A) / ln(1+i)`.
///
/// Devuelve `null` si el abono no cubre ni el interés del primer periodo
/// (`A ≤ S·i`): la deuda no baja y es impagable con ese abono (mismo principio
/// que la trampa del pago mínimo). Cuando hay solución, redondeamos hacia
/// arriba: el último mes paga menos, pero igual es un mes del calendario.
///
/// Es el cálculo instantáneo para el "what-if" (pago → fecha). Para mostrar la
/// tabla y los intereses al peso, usar una simulación entera mes a mes.
int? monthsToPayoffFixed({
  required Money balance,
  required double annualEffectiveRate,
  required Money payment,
}) {
  final i = eaToMonthly(annualEffectiveRate);
  final s = balance.pesos.toDouble();
  final a = payment.pesos.toDouble();

  // Sin un pago positivo no hay plazo posible (y evita `Infinity.ceil()` /
  // `NaN.ceil()` cuando además la tasa es 0 → división por cero). Hallazgo N39.
  if (a <= 0) return null;

  // Sin interés (préstamo familiar): división simple. Evita log(1)=0 → /0.
  if (i == 0) return (s / a).ceil();

  // Si el abono no supera el interés del primer mes, no hay solución real.
  if (a <= s * i) return null;

  final n = -log(1 - s * i / a) / log(1 + i);
  return n.ceil();
}
