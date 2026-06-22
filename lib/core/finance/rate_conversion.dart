import 'dart:math';

/// Frecuencia con la que se cobra una tasa periódica. El gota a gota y el fiado
/// con interés se pactan "por día / por semana / cada quince / por mes": el
/// usuario nunca dice "E.A.". Convertimos todo a E.A. para poder compararlo con
/// la usura y para concientizar del costo real (informe §3).
enum RateFrequency {
  diaria(360), // convención comercial colombiana de 360 días (no 365)
  semanal(52),
  quincenal(24), // "cada 15" = 24 al año (no 26)
  mensual(12);

  final int periodsPerYear;
  const RateFrequency(this.periodsPerYear);
}

/// Convierte una tasa Efectiva Anual a su equivalente mensual con interés
/// **COMPUESTO**: `i_m = (1+EA)^(1/12) − 1`.
///
/// El porqué: 12 capitalizaciones mensuales tienen que reconstruir el año.
/// Dividir EA/12 (tasa "nominal") subestima la mensual — error clásico que
/// distorsiona el costo del crédito. Ej.: 15% E.A. → 1,1715% mensual (NO 1,25%).
double eaToMonthly(double ea) => pow(1 + ea, 1 / 12).toDouble() - 1;

/// Convierte una tasa mensual a Efectiva Anual: `EA = (1+i_m)^12 − 1`.
/// Inversa exacta de [eaToMonthly]. Ej.: 1,5% mensual → 19,56% E.A. (NO 18%).
double monthlyToEa(double monthly) => pow(1 + monthly, 12).toDouble() - 1;

/// Convierte una tasa periódica (en su frecuencia nativa) a Efectiva Anual:
/// `EA = (1 + i_periodo)^(periodos_por_año) − 1`.
///
/// Es la conversión que hace "honesto" el costo de un gota a gota: el prestamista
/// dice "te cobro el 20%" (mensual) y el motor revela el ~791,6% E.A. Devolvemos
/// el número crudo; capear/etiquetar para la UI es cosa de presentación.
double periodicToEa(double ratePerPeriod, RateFrequency freq) =>
    pow(1 + ratePerPeriod, freq.periodsPerYear).toDouble() - 1;

/// Atajo: tasa periódica → mensual compuesta, pasando por E.A.
double periodicToMonthly(double ratePerPeriod, RateFrequency freq) =>
    eaToMonthly(periodicToEa(ratePerPeriod, freq));
