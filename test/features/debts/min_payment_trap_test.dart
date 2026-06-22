import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/debts/domain/min_payment_trap.dart';

void main() {
  const rule = MinimumPaymentRule(percent: 0.04, floor: Money(50000));

  group('Trampa del pago mínimo (saldo 1.500.000, 28% E.A.)', () {
    final base = simulateMinimumPayment(
      balance: const Money(1500000),
      annualEffectiveRate: 0.28,
      rule: rule,
    );

    test('solo el mínimo: termina, pero en 46 meses y mucho interés', () {
      expect(base.neverPaysOff, isFalse);
      expect(base.months, 46);
      expect(base.totalInterest, const Money(802316));
      expect(base.totalPaid, const Money(2302316));
    });

    test('mínimo + 100.000: 12 meses y ahorra intereses', () {
      final plus = simulateMinimumPayment(
        balance: const Money(1500000),
        annualEffectiveRate: 0.28,
        rule: rule,
        extra: const Money(100000),
      );
      expect(plus.months, 12);
      expect(plus.totalInterest, const Money(195639));
      expect(base.totalInterest.pesos - plus.totalInterest.pesos, 606677);
      expect(base.months! - plus.months!, 34);
    });
  });

  test('H6: tarjeta de % SIN piso que SÍ decrece no marca falsa trampa', () {
    // % (4%) por encima de la tasa mensual de un 32% E.A. (~2,34%): la deuda
    // baja. Antes, con piso 0, el redondeo en la cola daba un falso "no se acaba".
    final outcome = simulateMinimumPayment(
      balance: const Money(1500000),
      annualEffectiveRate: 0.32,
      rule: const MinimumPaymentRule(percent: 0.04, floor: Money.zero),
    );
    expect(outcome.neverPaysOff, isFalse);
    expect(outcome.months, isNotNull);
    expect(outcome.months, greaterThan(0));
  });

  test('caso trampa: el mínimo no cubre el interés → nunca se paga', () {
    // Saldo 3.000.000, usura 28,79% E.A., mínimo 1,5% con piso 50.000.
    // Interés del mes 1 ($63.925) > mínimo ($50.000) → la deuda crece.
    final trap = simulateMinimumPayment(
      balance: const Money(3000000),
      annualEffectiveRate: 0.2879,
      rule: const MinimumPaymentRule(percent: 0.015, floor: Money(50000)),
    );
    expect(trap.neverPaysOff, isTrue);
    expect(trap.months, isNull);
  });
}
