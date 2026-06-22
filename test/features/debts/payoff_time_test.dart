import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/debts/domain/payoff_time.dart';

void main() {
  group('Tiempo hasta saldar con abono fijo', () {
    test('con interés (3.000.000, 28,79% E.A., abono 150.000) → 27 meses', () {
      expect(
        monthsToPayoffFixed(
          balance: const Money(3000000),
          annualEffectiveRate: 0.2879,
          payment: const Money(150000),
        ),
        27,
      );
    });

    test('abono no cubre el interés → null (impagable)', () {
      expect(
        monthsToPayoffFixed(
          balance: const Money(3000000),
          annualEffectiveRate: 0.2879,
          payment: const Money(60000),
        ),
        isNull,
      );
    });

    test('sin interés (préstamo familiar): división simple', () {
      expect(
        monthsToPayoffFixed(
          balance: const Money(1000000),
          annualEffectiveRate: 0.0,
          payment: const Money(150000),
        ),
        7,
      );
    });

    test('pago 0 con tasa 0 → null sin lanzar (N39)', () {
      // Antes: (saldo/0).ceil() = Infinity.ceil() → UnsupportedError.
      expect(
        monthsToPayoffFixed(
          balance: const Money(1000000),
          annualEffectiveRate: 0.0,
          payment: Money.zero,
        ),
        isNull,
      );
      expect(
        monthsToPayoffFixed(
          balance: Money.zero,
          annualEffectiveRate: 0.0,
          payment: Money.zero,
        ),
        isNull,
      );
    });
  });
}
