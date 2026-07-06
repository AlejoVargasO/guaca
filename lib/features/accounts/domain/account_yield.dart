import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/finance/rate_conversion.dart';

/// Rendimiento mensual **proyectado** en pesos de un saldo a una tasa E.A.
/// (usa la tasa mensual equivalente, interés compuesto). Es una ESTIMACIÓN
/// informativa: el banco liquida con sus propias bases, cortes y retención en
/// la fuente — por eso Guaca proyecta pero nunca acredita plata sola.
int projectedMonthlyYield({required int balance, required double ea}) {
  if (balance <= 0 || ea <= 0) return 0;
  return (balance * eaToMonthly(ea)).round();
}

/// Σ del rendimiento mensual proyectado de las cuentas que rinden (tasa
/// capturada y saldo positivo). Para el encabezado de Cuentas.
int totalProjectedMonthlyYield(Iterable<Account> accounts) {
  var total = 0;
  for (final a in accounts) {
    final ea = a.interestRateEa;
    if (ea == null) continue;
    total += projectedMonthlyYield(balance: a.balance, ea: ea);
  }
  return total;
}
