import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/features/reports/domain/net_worth_trend.dart';

void main() {
  test('un solo punto: sin tendencia, delta null', () {
    const t = NetWorthTrend([1000000]);
    expect(t.hasTrend, isFalse);
    expect(t.current, 1000000);
    expect(t.monthDelta, isNull);
  });

  test('varios puntos: current y delta del último mes', () {
    const t = NetWorthTrend([800000, 1000000, 1100000]);
    expect(t.hasTrend, isTrue);
    expect(t.current, 1100000);
    expect(t.monthDelta, 100000); // 1.100.000 − 1.000.000
  });

  test('delta negativo cuando el patrimonio baja', () {
    const t = NetWorthTrend([1000000, 900000]);
    expect(t.monthDelta, -100000);
  });

  test('patrimonio negativo: min/max y bordes del eje incluyen el 0', () {
    const t = NetWorthTrend([-500000, -200000, 100000]);
    expect(t.minValue, -500000);
    expect(t.maxValue, 100000);
    expect(t.chartMinY, lessThan(0)); // deja ver el negativo
    expect(t.chartMaxY, greaterThanOrEqualTo(100000)); // incluye el positivo
  });

  test('todo positivo: el eje arranca en 0 (no recorta la base)', () {
    const t = NetWorthTrend([1000000, 1200000]);
    expect(t.chartMinY, 0);
    expect(t.chartMaxY, greaterThan(1200000));
  });
}
