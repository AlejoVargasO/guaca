import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/finance/amortization.dart';
import 'package:guaca/core/finance/rate_conversion.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/recurring/domain/recurrence_schedule.dart'
    show daysInMonth;

/// Cálculos puros de una **compra a cuotas** (`InstallmentPurchase`): cuota,
/// saldo pendiente, próxima cuota y avance (N36/N37 Etapa 3, Modelo C).
///
/// Una sola fuente de verdad: reusa el motor de amortización del préstamo francés
/// (`buildFrenchPlan`/`frenchInstallment`), que ya maneja `monthlyRate == 0`
/// (MSI: reparte el capital en N cuotas iguales y la última absorbe el residuo del
/// redondeo). Por eso NO guardamos la cuota ni el pendiente en la tabla: se
/// calculan, y no hay un dato que pueda contradecir el cálculo.

/// El calendario de amortización del plan (mes a mes). Fuente única para el
/// pendiente y la próxima cuota. MSI ⇒ `tasaEa == 0` ⇒ cuotas iguales de capital.
AmortizationPlan installmentSchedule(InstallmentPurchase p) => buildFrenchPlan(
      principal: Money(p.principal),
      annualEffectiveRate: p.tasaEa,
      installments: p.installments,
    );

/// La cuota fija "nominal" del plan (lo que el usuario ve como "tu cuota"): MSI
/// reparte el principal en N; con interés es la cuota francesa. La última cuota
/// real puede diferir unos pesos por el residuo (ver [nextInstallmentAmount]).
Money installmentAmount(InstallmentPurchase p) => frenchInstallment(
      principal: Money(p.principal),
      monthlyRate: eaToMonthly(p.tasaEa),
      installments: p.installments,
    );

/// Saldo **pendiente** tras las cuotas ya pagadas (`installmentsPaid`). Es lo que
/// el plan resta del cupo disponible y de "Tu dinero" (parte de la deuda de la
/// tarjeta). `principal` si no se ha pagado nada; 0 si ya se pagaron todas.
Money remainingBalance(InstallmentPurchase p) {
  final paid = p.installmentsPaid;
  if (paid <= 0) return Money(p.principal);
  if (paid >= p.installments) return Money.zero;
  // schedule[k-1].balance = saldo DESPUÉS de pagar la k-ésima cuota.
  return installmentSchedule(p).schedule[paid - 1].balance;
}

/// El monto **exacto** de la próxima cuota a pagar (la fila `installmentsPaid` del
/// calendario, 0-based). La **última** difiere por el residuo del redondeo, por eso
/// se toma del calendario y no de [installmentAmount]. 0 si el plan ya está
/// completo. Es el monto que se cobra (y bloquea) al "Registrar cuota": así el
/// banco baja exactamente lo mismo que avanza el plan.
Money nextInstallmentAmount(InstallmentPurchase p) {
  if (p.installmentsPaid >= p.installments) return Money.zero;
  return installmentSchedule(p).schedule[p.installmentsPaid].payment;
}

/// Cuotas que faltan por pagar.
int installmentsRemaining(InstallmentPurchase p) =>
    p.installments - p.installmentsPaid;

/// ¿Ya se pagaron todas las cuotas? (coincide con `isSettled` tras el último pago).
bool isInstallmentComplete(InstallmentPurchase p) =>
    p.installmentsPaid >= p.installments;

/// Fecha estimada de la próxima cuota: la compra ancla el "mes 0" y cada cuota
/// pagada avanza un mes (la cuota k vence `purchaseDate + k meses`). Para mostrar
/// y recordar; asume pago mensual puntual. Si ya está completo, la fecha de la
/// última cuota. El día se topa al último del mes destino (una compra el 31 de
/// enero vence a FIN de febrero, no el 3 de marzo — `DateTime(y, 2, 31)`
/// desborda en Dart; invariante de CONCERNS.md).
DateTime nextDueDate(InstallmentPurchase p) {
  final n = isInstallmentComplete(p) ? p.installments : p.installmentsPaid + 1;
  final anchor = DateTime(p.purchaseDate.year, p.purchaseDate.month + n, 1);
  return DateTime(anchor.year, anchor.month,
      p.purchaseDate.day.clamp(1, daysInMonth(anchor.year, anchor.month)));
}
