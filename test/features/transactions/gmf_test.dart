import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/features/transactions/domain/gmf.dart';

/// Lógica pura del 4×1000 (GMF) y su exención.
void main() {
  const uvt = 52374;
  const rate = 0.004;

  test('el tope de exención son 350 UVT (~\$18.330.900 en 2026)', () {
    expect(gmfExemptionThreshold(uvt), 350 * 52374);
    expect(gmfExemptionThreshold(uvt), 18330900);
  });

  group('computeGmf', () {
    int gmf({
      required int amount,
      String? from,
      String? to,
      bool card = false,
      bool exempt = false,
      int debits = 0,
    }) =>
        computeGmf(
          amount: amount,
          fromInstitutionCode: from,
          toInstitutionCode: to,
          isCardPayment: card,
          originExempt: exempt,
          monthlyDebitsSoFar: debits,
          uvt: uvt,
          rate: rate,
        );

    test('caso común: 0,4% del monto', () {
      expect(gmf(amount: 500000, from: 'bancolombia', to: 'nequi'), 2000);
    });

    test('pago de tarjeta NO grava', () {
      expect(gmf(amount: 500000, from: 'bancolombia', card: true), 0);
    });

    test('entre cuentas del MISMO banco NO grava', () {
      expect(gmf(amount: 500000, from: 'bancolombia', to: 'bancolombia'), 0);
    });

    test('retiro a efectivo (destino sin institución) SÍ grava', () {
      expect(gmf(amount: 200000, from: 'bancolombia', to: null), 800);
    });

    test('cuenta marcada bajo el tope: exenta', () {
      expect(
        gmf(amount: 500000, from: 'bancolombia', to: 'nequi', exempt: true),
        0,
      );
    });

    test('cuenta marcada que cruza el tope: grava solo el excedente', () {
      const debits = 18000000; // ya consumido este mes
      const amount = 1000000;
      final excedente = amount - (gmfExemptionThreshold(uvt) - debits);
      expect(
        gmf(
            amount: amount,
            from: 'bancolombia',
            to: 'nequi',
            exempt: true,
            debits: debits),
        (excedente * rate).round(),
      );
    });

    test('cuenta marcada con el tope agotado: grava todo', () {
      expect(
        gmf(
            amount: 500000,
            from: 'bancolombia',
            to: 'nequi',
            exempt: true,
            debits: 20000000),
        2000,
      );
    });

    test('monto 0 → 0', () {
      expect(gmf(amount: 0, from: 'bancolombia', to: 'nequi'), 0);
    });
  });
}
