// El 4×1000 (GMF) y su exención, como lógica pura (sin BD ni reloj).

/// Exención del 4×1000: **350 UVT al mes** por cuenta de ahorro marcada.
const int kGmfExemptionUvt = 350;

/// Tope mensual en pesos de la exención del 4×1000 para una cuenta marcada, a
/// partir de la UVT vigente (350 UVT). ~$18.330.900 con la UVT 2026 ($52.374).
int gmfExemptionThreshold(int uvt) => kGmfExemptionUvt * uvt;

/// Calcula el 4×1000 (GMF) en pesos de una transferencia/retiro, aplicando las
/// exenciones de ley. Función pura; 0 si está exento.
///
/// No grava:
///   - **Pagos de tarjeta de crédito** ([isCardPayment]).
///   - Transferencias entre cuentas propias del **mismo banco** (mismo
///     [fromInstitutionCode] no nulo == [toInstitutionCode]).
///   - El tramo dentro del **tope mensual** de una cuenta de ahorro **marcada**
///     ([originExempt]): exenta hasta 350 UVT/mes acumulados ([monthlyDebitsSoFar]);
///     solo grava el excedente sobre el tope.
int computeGmf({
  required int amount,
  required String? fromInstitutionCode,
  required String? toInstitutionCode,
  required bool isCardPayment,
  required bool originExempt,
  required int monthlyDebitsSoFar,
  required int uvt,
  required double rate,
}) {
  if (amount <= 0) return 0;
  if (isCardPayment) return 0;
  if (fromInstitutionCode != null && fromInstitutionCode == toInstitutionCode) {
    return 0;
  }
  var taxable = amount;
  if (originExempt) {
    final threshold = gmfExemptionThreshold(uvt);
    final remaining = (threshold - monthlyDebitsSoFar).clamp(0, threshold);
    taxable = (amount - remaining).clamp(0, amount);
  }
  return (taxable * rate).round();
}
