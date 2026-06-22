import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/debts/domain/dti.dart';

void main() {
  group('dtiLevelFor — umbrales 30/40', () {
    test('< 30% es sano', () {
      expect(dtiLevelFor(0.0), DtiLevel.healthy);
      expect(dtiLevelFor(0.29), DtiLevel.healthy);
    });
    test('30%–40% es atención (bordes incluidos)', () {
      expect(dtiLevelFor(0.30), DtiLevel.caution);
      expect(dtiLevelFor(0.35), DtiLevel.caution);
      expect(dtiLevelFor(0.40), DtiLevel.caution);
    });
    test('> 40% es alto', () {
      expect(dtiLevelFor(0.4001), DtiLevel.high);
      expect(dtiLevelFor(1.2), DtiLevel.high);
    });
  });

  group('DtiStatus', () {
    test('ratio = cuotas / ingreso y el nivel se deriva', () {
      const status = DtiStatus(
        monthlyDebtPayments: Money(300000),
        monthlyIncome: Money(1000000),
        incomeIsManual: false,
      );
      expect(status.ratio, closeTo(0.30, 1e-9));
      expect(status.level, DtiLevel.caution);
      expect(status.progress, closeTo(0.30, 1e-9));
    });

    test(
      'cuotas mayores que el ingreso: ratio > 1 pero progreso se capa en 1',
      () {
        const status = DtiStatus(
          monthlyDebtPayments: Money(1500000),
          monthlyIncome: Money(1000000),
          incomeIsManual: true,
        );
        expect(status.ratio, closeTo(1.5, 1e-9));
        expect(status.level, DtiLevel.high);
        expect(status.progress, 1.0);
      },
    );

    test('el % mostrado y el nivel nunca se contradicen en el borde', () {
      // ratio 0,299 redondea a 30% → el nivel se deriva de ese 30% (atención),
      // así el número y la etiqueta coinciden.
      const status = DtiStatus(
        monthlyDebtPayments: Money(299000),
        monthlyIncome: Money(1000000),
        incomeIsManual: false,
      );
      expect(status.displayPercent, 30);
      expect(status.level, DtiLevel.caution);
    });
  });
}
