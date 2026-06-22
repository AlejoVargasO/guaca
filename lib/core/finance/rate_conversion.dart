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

/// Techo de E.A. (como fracción) para que ninguna tasa patológica produzca un
/// valor **no finito** o un crecimiento que **desborde el int64** del motor de
/// pagos. Una tasa diaria desorbitada (≳26%/día) lleva `pow(1+r, 360)` a
/// Infinity; `(saldo·tasa).round()` lanzaría `UnsupportedError` y rompería DTI,
/// Plan, Dashboard y Reportes (N5), o saturaría a int64 dando cifras basura y un
/// falso "se salda" con interés negativo (N6/N40). Con este techo la tasa
/// mensual queda < ~600%/mes, holgadamente por debajo del punto de overflow, y
/// las tasas reales (incluso un gota a gota brutal de 20%/día) quedan intactas.
const double maxAnnualEffectiveRate = 1e33;

/// Acota una E.A. al rango finito seguro: Infinity/NaN → techo; por encima del
/// techo → techo; el resto sin tocar (no afecta tasas reales).
double _capEa(double ea) {
  if (!ea.isFinite) return maxAnnualEffectiveRate;
  return ea > maxAnnualEffectiveRate ? maxAnnualEffectiveRate : ea;
}

/// Convierte una tasa Efectiva Anual a su equivalente mensual con interés
/// **COMPUESTO**: `i_m = (1+EA)^(1/12) − 1`.
///
/// El porqué: 12 capitalizaciones mensuales tienen que reconstruir el año.
/// Dividir EA/12 (tasa "nominal") subestima la mensual — error clásico que
/// distorsiona el costo del crédito. Ej.: 15% E.A. → 1,1715% mensual (NO 1,25%).
/// La E.A. se acota a [maxAnnualEffectiveRate] para no producir una mensual no
/// finita aguas abajo (ver N5).
double eaToMonthly(double ea) => pow(1 + _capEa(ea), 1 / 12).toDouble() - 1;

/// Convierte una tasa mensual a Efectiva Anual: `EA = (1+i_m)^12 − 1`.
/// Inversa exacta de [eaToMonthly]. Ej.: 1,5% mensual → 19,56% E.A. (NO 18%).
double monthlyToEa(double monthly) => _capEa(pow(1 + monthly, 12).toDouble() - 1);

/// Convierte una tasa periódica (en su frecuencia nativa) a Efectiva Anual:
/// `EA = (1 + i_periodo)^(periodos_por_año) − 1`.
///
/// Es la conversión que hace "honesto" el costo de un gota a gota: el prestamista
/// dice "te cobro el 20%" (mensual) y el motor revela el ~791,6% E.A. Devolvemos
/// el número acotado a [maxAnnualEffectiveRate]; capear/etiquetar para la UI es
/// cosa de presentación.
double periodicToEa(double ratePerPeriod, RateFrequency freq) =>
    _capEa(pow(1 + ratePerPeriod, freq.periodsPerYear).toDouble() - 1);

/// Atajo: tasa periódica → mensual compuesta, pasando por E.A.
double periodicToMonthly(double ratePerPeriod, RateFrequency freq) =>
    eaToMonthly(periodicToEa(ratePerPeriod, freq));
