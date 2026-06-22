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

    test('negativo usa el guion U+2212 y el símbolo pegado', () {
      expect(const Money(-1000).format(), '−\$1.000');
      // No debe contener el guion ASCII (U+002D).
      expect(const Money(-1000).format().contains('-'), isFalse);
    });

    group('tryParse', () {
      test('acepta dígitos y separadores de miles', () {
        expect(Money.tryParse('1200000')?.pesos, 1200000);
        expect(Money.tryParse('1.200.000')?.pesos, 1200000);
        expect(Money.tryParse(r'$ 1.200.000')?.pesos, 1200000);
      });

      test('vacío o sin dígitos devuelve null', () {
        expect(Money.tryParse(''), isNull);
        expect(Money.tryParse('   '), isNull);
        expect(Money.tryParse('abc'), isNull);
      });

      test('rechaza guiones malformados (no los coacciona a 0)', () {
        expect(Money.tryParse('1-2'), isNull);
        expect(Money.tryParse('5-'), isNull);
        expect(Money.tryParse('--5'), isNull);
        expect(Money.tryParse('-'), isNull);
      });

      test('negativo solo si allowNegative', () {
        expect(Money.tryParse('-5'), isNull);
        expect(Money.tryParse('-5', allowNegative: true)?.pesos, -5);
        expect(Money.tryParse('−5', allowNegative: true)?.pesos, -5);
      });

      test('desborde de int64 devuelve null', () {
        expect(Money.tryParse('9223372036854775807')?.pesos,
            9223372036854775807);
        expect(Money.tryParse('9223372036854775808'), isNull);
        expect(Money.tryParse('99999999999999999999'), isNull);
      });

      test('rechaza decimales y espacios internos (COP es entero, no coacciona)',
          () {
        // Antes '1.5' se colaba como 15 (viola-contrato); ahora es null.
        expect(Money.tryParse('1.5'), isNull);
        expect(Money.tryParse('1.234.5'), isNull);
        expect(Money.tryParse('1,5'), isNull); // coma decimal es_CO
        expect(Money.tryParse('10 5'), isNull); // espacio interno
        expect(Money.tryParse('1\n000'), isNull); // salto de línea
        // El separador de miles bien formado sigue siendo válido.
        expect(Money.tryParse('1.200')?.pesos, 1200);
        expect(Money.tryParse('1.234.567')?.pesos, 1234567);
      });
    });
  });
}
