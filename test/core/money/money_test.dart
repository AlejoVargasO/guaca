import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/money/money.dart';

void main() {
  group('Money', () {
    test('formatea en pesos colombianos con el símbolo adelante', () {
      expect(const Money(500000).format(), r'$500.000');
      expect(const Money(1200000).format(), r'$1.200.000');
      expect(Money.zero.format(), r'$0');
    });

    test('suma y resta devuelven valores nuevos', () {
      expect((const Money(1000) + const Money(500)).pesos, 1500);
      expect((const Money(1000) - const Money(1500)).pesos, -500);
    });

    test('signo: negativo, positivo, cero y valor absoluto', () {
      expect(const Money(-500).isNegative, isTrue);
      expect(const Money(500).isPositive, isTrue);
      expect(Money.zero.isZero, isTrue);
      expect(const Money(-500).abs.pesos, 500);
    });

    test('multiplica por un factor y redondea al peso', () {
      expect((const Money(1000) * 1.5).pesos, 1500);
      expect((const Money(1000) * 0.3334).pesos, 333);
    });

    test('igualdad por valor', () {
      expect(const Money(1000), const Money(1000));
      expect(const Money(1000) == const Money(2000), isFalse);
    });
  });
}
