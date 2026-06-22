import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/features/debts/domain/usura_status.dart';

void main() {
  group('usuraLevelFor (techo de usura jun 2026 = 28,79%)', () {
    const usura = 0.2879;

    test('ok cuando está holgadamente por debajo', () {
      expect(usuraLevelFor(0.15, usura), UsuraLevel.ok);
    });

    test('near cuando se acerca al techo (≥ 90%)', () {
      expect(usuraLevelFor(0.26, usura), UsuraLevel.near); // 0,26 ≥ 0,259
    });

    test('over cuando iguala o supera (incl. gota a gota)', () {
      expect(usuraLevelFor(0.2879, usura), UsuraLevel.over);
      expect(usuraLevelFor(7.9, usura), UsuraLevel.over); // 20% mensual
    });

    test('sin usura conocida no alarma (ok)', () {
      expect(usuraLevelFor(0.5, null), UsuraLevel.ok);
    });
  });
}
