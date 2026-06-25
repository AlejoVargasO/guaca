import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/features/reports/domain/net_worth_trend.dart';

NetWorthPoint _p(int year, int month, int value) =>
    NetWorthPoint(DateTime(year, month), value);

void main() {
  test('un solo punto: sin tendencia, delta null', () {
    final t = NetWorthTrend([_p(2026, 6, 1000000)]);
    expect(t.hasTrend, isFalse);
    expect(t.current, 1000000);
    expect(t.lastDelta, isNull);
    expect(t.previousMonth, isNull);
  });

  test('meses consecutivos: delta del mes y lastTwoConsecutive', () {
    final t = NetWorthTrend([
      _p(2026, 4, 800000),
      _p(2026, 5, 1000000),
      _p(2026, 6, 1100000),
    ]);
    expect(t.hasTrend, isTrue);
    expect(t.current, 1100000);
    expect(t.lastDelta, 100000); // 1.100.000 − 1.000.000
    expect(t.lastTwoConsecutive, isTrue);
    expect(t.spanMonths, 2); // abr→jun
  });

  test('hueco de meses: hay delta pero NO es "este mes" (no consecutivos)', () {
    final t = NetWorthTrend([
      _p(2026, 3, 1000000),
      _p(2026, 6, 1430000), // se saltó abril y mayo
    ]);
    expect(t.lastDelta, 430000);
    expect(t.lastTwoConsecutive, isFalse); // marzo→junio no son seguidos
    expect(t.previousMonth, DateTime(2026, 3));
    expect(t.spanMonths, 3); // el eje X abarca 3 meses, no 1
  });

  test('cruce de año cuenta como meses consecutivos', () {
    final t = NetWorthTrend([_p(2025, 12, 100000), _p(2026, 1, 200000)]);
    expect(t.lastTwoConsecutive, isTrue);
    expect(t.spanMonths, 1);
  });

  test('xOf posiciona por distancia real en meses (los huecos se ven)', () {
    final pMar = _p(2026, 3, 1000000);
    final pJun = _p(2026, 6, 1430000);
    final t = NetWorthTrend([pMar, pJun]);
    expect(t.xOf(pMar), 0);
    expect(t.xOf(pJun), 3); // 3 meses después, no 1
  });

  test('patrimonio negativo: min/max y bordes del eje incluyen el 0', () {
    final t = NetWorthTrend([
      _p(2026, 4, -500000),
      _p(2026, 5, -200000),
      _p(2026, 6, 100000),
    ]);
    expect(t.minValue, -500000);
    expect(t.maxValue, 100000);
    expect(t.chartMinY, lessThan(0)); // deja ver el negativo
    expect(t.chartMaxY, greaterThanOrEqualTo(100000)); // incluye el positivo
  });

  test('todo positivo: el eje arranca en 0 (no recorta la base)', () {
    final t = NetWorthTrend([_p(2026, 5, 1000000), _p(2026, 6, 1200000)]);
    expect(t.chartMinY, 0);
    expect(t.chartMaxY, greaterThan(1200000));
  });
}
