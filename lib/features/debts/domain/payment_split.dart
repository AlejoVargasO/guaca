import 'package:guaca/core/finance/rate_conversion.dart';

/// Desglose estimado de un pago a un crédito: cuánto fue interés y cuánto
/// capital. **Informativo** (Oleada 2, slice 4): no cambia la mecánica del
/// dinero — el saldo baja por el monto completo del pago —, solo responde
/// "¿cuánto interés pagué?".
class PaymentSplit {
  /// Porción de interés, en pesos. Siempre `0 ≤ interest ≤ amount`.
  final int interest;

  /// Porción de capital, en pesos: `amount − interest`.
  final int principal;

  const PaymentSplit({required this.interest, required this.principal});
}

/// Estima el desglose de un pago de [amount] pesos sobre un crédito que debía
/// [balanceBefore] pesos a una tasa de [tasaEa] (fracción E.A.).
///
/// La regla es la del extracto: el interés del periodo es **un ciclo mensual
/// compuesto sobre el saldo previo** — `round(balanceBefore × i_mensual)` con
/// `i_mensual = (1+EA)^(1/12) − 1` — capeado al monto del pago (un pago chico
/// puede no cubrir ni el interés: entonces todo es interés y el capital es 0).
/// Es SIEMPRE un estimado (la UI lo rotula así): en una tarjeta no prorratea
/// días entre pagos ni distingue compras dentro/fuera del ciclo (el banco sí);
/// y en un préstamo francés solo coincide con el interés real de la cuota
/// mientras el saldo en GUACA refleje el capital real (p. ej. la primera
/// cuota) — como el saldo baja por el monto COMPLETO de cada pago, en cuotas
/// siguientes queda por debajo del capital del banco y el estimado subestima
/// el interés. No construir encima asumiendo exactitud (p. ej. un certificado
/// de intereses).
///
/// Bordes: saldo previo ≤ 0 o tasa ≤ 0 → interés 0 (todo capital). La tasa ya
/// viene acotada por [eaToMonthly] (techo finito), así que el producto no
/// desborda con saldos reales.
PaymentSplit estimatePaymentSplit({
  required int balanceBefore,
  required double tasaEa,
  required int amount,
}) {
  var interest = 0;
  if (balanceBefore > 0 && tasaEa > 0) {
    interest = (balanceBefore * eaToMonthly(tasaEa)).round();
    if (interest > amount) interest = amount;
    if (interest < 0) interest = 0; // tasa patológica: nunca interés negativo
  }
  return PaymentSplit(interest: interest, principal: amount - interest);
}

/// Totales de un año de pagos, para el encabezado de "Ver pagos". Puro y
/// testeable sin streams (lección Etapa 3).
class PaymentYearTotals {
  /// Total pagado en el año (incluye pagos sin desglose).
  final int paidTotal;

  /// Interés estimado del año (solo pagos CON desglose).
  final int interest;

  /// Capital del año (solo pagos CON desglose).
  final int principal;

  /// Cuántos pagos del año no tienen desglose (anteriores a la v17): sus pesos
  /// están en [paidTotal] pero no reparten entre capital/interés.
  final int withoutSplit;

  const PaymentYearTotals({
    required this.paidTotal,
    required this.interest,
    required this.principal,
    required this.withoutSplit,
  });

  bool get isEmpty => paidTotal == 0 && withoutSplit == 0;
}

/// Suma los pagos de [year]: cada pago aporta su monto al total y, si tiene
/// desglose ([interest] no nulo), reparte entre interés y capital.
PaymentYearTotals yearPaymentTotals(
  Iterable<({DateTime date, int amount, int? interest})> payments, {
  required int year,
}) {
  var paid = 0;
  var interest = 0;
  var principal = 0;
  var withoutSplit = 0;
  for (final p in payments) {
    if (p.date.year != year) continue;
    paid += p.amount;
    final i = p.interest;
    if (i == null) {
      withoutSplit++;
    } else {
      interest += i;
      principal += p.amount - i;
    }
  }
  return PaymentYearTotals(
    paidTotal: paid,
    interest: interest,
    principal: principal,
    withoutSplit: withoutSplit,
  );
}
