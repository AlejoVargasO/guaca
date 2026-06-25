import 'dart:math' as math;

/// Resumen puro de la tendencia de **patrimonio neto** para la tarjeta de
/// Reportes (N36/N37 Etapa 4), a partir de los valores mensuales (cronológicos,
/// del más viejo al más nuevo). Aislado del widget para poder probarlo.
class NetWorthTrend {
  /// Patrimonio por mes, en pesos enteros, viejo → nuevo. **Puede tener negativos**
  /// (deudas > activos). No vacío (el llamador filtra antes).
  final List<int> values;

  const NetWorthTrend(this.values);

  /// Hay tendencia que graficar (≥ 2 puntos). Con 1 punto, la tarjeta muestra un
  /// estado vacío amistoso ("se irá dibujando mes a mes").
  bool get hasTrend => values.length >= 2;

  /// El patrimonio de hoy (último mes).
  int get current => values.last;

  /// Cuánto cambió frente al mes anterior (positivo = subió). `null` con 1 punto.
  int? get monthDelta =>
      hasTrend ? current - values[values.length - 2] : null;

  int get minValue => values.reduce(math.min);
  int get maxValue => values.reduce(math.max);

  /// Límite inferior del eje Y del gráfico: incluye el 0 (para ver el cruce) y deja
  /// un margen bajo el mínimo si hay negativos.
  double get chartMinY {
    final lo = math.min(0, minValue).toDouble();
    return lo == 0 ? 0 : lo * 1.05;
  }

  /// Límite superior del eje Y: incluye el 0 y deja margen sobre el máximo.
  double get chartMaxY {
    final hi = math.max(0, maxValue).toDouble();
    return hi == 0 ? 1 : hi * 1.05;
  }
}
