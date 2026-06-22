import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/finance/rate_conversion.dart';

void main() {
  group('Conversión de tasas (interés compuesto)', () {
    test('E.A. → mensual NO es EA/12', () {
      // 15% E.A. → 1,17149% mensual (no 1,25%); 24% E.A. → 1,80876%.
      expect(eaToMonthly(0.15), closeTo(0.01171492, 1e-7));
      expect(eaToMonthly(0.24), closeTo(0.01808758, 1e-7));
      // Contraste explícito: la conversión correcta difiere de EA/12.
      expect(eaToMonthly(0.15), lessThan(0.15 / 12));
    });

    test('mensual → E.A. NO es mensual·12', () {
      // 1,5% mensual → 19,5618% E.A. (no 18%). (1,015)^12 − 1 = 0,1956181715.
      expect(monthlyToEa(0.015), closeTo(0.1956181715, 1e-9));
    });

    test('round-trip E.A. → mensual → E.A. es exacto', () {
      expect(monthlyToEa(eaToMonthly(0.15)), closeTo(0.15, 1e-12));
    });

    test('periódica → E.A.: gota a gota 20% mensual ≈ 791,61% E.A.', () {
      expect(periodicToEa(0.20, RateFrequency.mensual), closeTo(7.9161005594, 1e-6));
    });

    test('frecuencias: periodos por año', () {
      expect(RateFrequency.diaria.periodsPerYear, 360);
      expect(RateFrequency.semanal.periodsPerYear, 52);
      expect(RateFrequency.quincenal.periodsPerYear, 24);
      expect(RateFrequency.mensual.periodsPerYear, 12);
    });

    test('una tasa patológica se acota a un valor finito (N5/N6/N40)', () {
      // 100%/día llevaría pow(2,360) ≈ 2,3e108 (finito pero desorbitado) y otras
      // aún más altas a Infinity; el tope evita non-finite y overflow aguas abajo.
      final ea = periodicToEa(1.0, RateFrequency.diaria);
      expect(ea.isFinite, isTrue);
      expect(ea, lessThanOrEqualTo(maxAnnualEffectiveRate));
      // Y la mensual derivada no es Infinity (no rompe (saldo·tasa).round()).
      final m = eaToMonthly(ea);
      expect(m.isFinite, isTrue);
      // Una E.A. directamente Infinity también se acota.
      expect(eaToMonthly(double.infinity).isFinite, isTrue);
      // Las tasas reales NO se tocan: 20%/día sigue intacto (< tope).
      expect(periodicToEa(0.20, RateFrequency.diaria),
          lessThan(maxAnnualEffectiveRate));
    });
  });
}
