import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/finance/rate_conversion.dart';
import 'package:guaca/features/debts/domain/payment_split.dart';

void main() {
  group('estimatePaymentSplit', () {
    test('un ciclo mensual compuesto sobre el saldo previo, el resto capital',
        () {
      const balance = 1000000;
      const ea = 0.28;
      final split = estimatePaymentSplit(
          balanceBefore: balance, tasaEa: ea, amount: 200000);
      final expectedInterest = (balance * eaToMonthly(ea)).round();
      expect(split.interest, expectedInterest);
      expect(split.principal, 200000 - expectedInterest);
      // Sanidad: 28% E.A. ≈ 2,08% mensual compuesta (no 28/12 = 2,33%).
      expect(split.interest, inInclusiveRange(20000, 21000));
    });

    test('un pago chico que no cubre el interés: todo interés, capital 0', () {
      final split = estimatePaymentSplit(
          balanceBefore: 5000000, tasaEa: 0.28, amount: 10000);
      expect(split.interest, 10000); // capeado al monto
      expect(split.principal, 0);
    });

    test('sin saldo previo no hay interés (todo capital)', () {
      final split =
          estimatePaymentSplit(balanceBefore: 0, tasaEa: 0.28, amount: 50000);
      expect(split.interest, 0);
      expect(split.principal, 50000);
    });

    test('tasa 0 (MSI/fiado): todo capital', () {
      final split = estimatePaymentSplit(
          balanceBefore: 300000, tasaEa: 0, amount: 50000);
      expect(split.interest, 0);
      expect(split.principal, 50000);
    });

    test('para un préstamo francés coincide con el interés de la PRIMERA cuota',
        () {
      // Interés del periodo del francés = saldo × i_mensual. Con el saldo aún
      // igual al capital real (primera cuota) el estimado coincide con el split
      // real; en cuotas siguientes el saldo en GUACA (que baja por el monto
      // completo de cada pago) queda por debajo del capital del banco y el
      // estimado SUBESTIMA el interés — limitación documentada del modelo
      // informativo (por eso la UI lo rotula "estimado").
      const balance = 10000000;
      const ea = 0.18;
      final cuotaInterest = (balance * eaToMonthly(ea)).round();
      final split = estimatePaymentSplit(
          balanceBefore: balance, tasaEa: ea, amount: 500000);
      expect(split.interest, cuotaInterest);
    });

    test('tasa patológica (Infinity) no revienta: interés finito y capeado',
        () {
      final split = estimatePaymentSplit(
          balanceBefore: 1000000,
          tasaEa: double.infinity,
          amount: 200000);
      expect(split.interest, 200000); // capeado al monto, sin overflow
      expect(split.principal, 0);
    });
  });

  group('yearPaymentTotals', () {
    test('suma solo el año pedido y reparte con desglose', () {
      final totals = yearPaymentTotals([
        (date: DateTime(2026, 2, 10), amount: 100000, interest: 20000),
        (date: DateTime(2026, 8, 1), amount: 50000, interest: 5000),
        (date: DateTime(2025, 12, 30), amount: 999999, interest: 1), // otro año
      ], year: 2026);
      expect(totals.paidTotal, 150000);
      expect(totals.interest, 25000);
      expect(totals.principal, 125000);
      expect(totals.withoutSplit, 0);
      expect(totals.isEmpty, isFalse);
    });

    test('los pagos sin desglose cuentan en "pagado" pero no reparten', () {
      final totals = yearPaymentTotals([
        (date: DateTime(2026, 3, 1), amount: 80000, interest: null),
        (date: DateTime(2026, 4, 1), amount: 100000, interest: 30000),
      ], year: 2026);
      expect(totals.paidTotal, 180000);
      expect(totals.interest, 30000);
      expect(totals.principal, 70000);
      expect(totals.withoutSplit, 1);
    });

    test('sin pagos del año: vacío', () {
      final totals = yearPaymentTotals([
        (date: DateTime(2025, 6, 1), amount: 80000, interest: null),
      ], year: 2026);
      expect(totals.isEmpty, isTrue);
    });
  });
}
