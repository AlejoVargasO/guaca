import 'dart:math' as math;

/// Un punto de la serie de patrimonio: el mes y su valor (puede ser negativo).
class NetWorthPoint {
  final DateTime month;
  final int value;
  const NetWorthPoint(this.month, this.value);
}

/// Resumen puro de la tendencia de **patrimonio neto** para la tarjeta de
/// Reportes (N36/N37 Etapa 4), a partir de los puntos mensuales (cronológicos,
/// del más viejo al más nuevo). Aislado del widget para poder probarlo.
///
/// Es **consciente del calendario**: los snapshots solo se graban cuando el usuario
/// abre la app, así que puede haber **meses sin punto** (huecos). Por eso el delta
/// del mes solo se rotula como tal si los dos últimos puntos son meses consecutivos;
/// si hay un hueco, el cambio abarca varios meses y no se debe llamar "este mes".
class NetWorthTrend {
  /// Patrimonio por mes, viejo → nuevo. No vacío (el llamador filtra antes).
  final List<NetWorthPoint> points;

  const NetWorthTrend(this.points);

  /// Hay tendencia que graficar (≥ 2 puntos).
  bool get hasTrend => points.length >= 2;

  /// El patrimonio de hoy (último punto).
  int get current => points.last.value;

  /// Cuánto cambió frente al **punto anterior** (positivo = subió). `null` con 1
  /// punto. Ojo: si hay hueco, abarca más de un mes (ver [lastTwoConsecutive]).
  int? get lastDelta =>
      hasTrend ? current - points[points.length - 2].value : null;

  /// El mes del punto anterior (para rotular el periodo del cambio, p. ej. "desde
  /// marzo" cuando hay hueco). `null` con 1 punto.
  DateTime? get previousMonth =>
      hasTrend ? points[points.length - 2].month : null;

  /// ¿Los dos últimos puntos son meses **consecutivos**? Solo entonces el cambio es
  /// "de este mes"; si no, hay meses sin registrar en medio.
  bool get lastTwoConsecutive {
    if (!hasTrend) return false;
    return monthIndex(points.last.month) -
            monthIndex(points[points.length - 2].month) ==
        1;
  }

  int get minValue => points.map((p) => p.value).reduce(math.min);
  int get maxValue => points.map((p) => p.value).reduce(math.max);

  /// Distancia en meses del primer al último punto (ancho real del eje X; con
  /// huecos es mayor que `points.length - 1`).
  int get spanMonths =>
      monthIndex(points.last.month) - monthIndex(points.first.month);

  /// Posición en el eje X de [p]: su distancia real en meses desde el primer punto.
  /// Así un hueco de meses se ve como un tramo más ancho (no se "pega" dos meses
  /// lejanos como si fueran seguidos).
  double xOf(NetWorthPoint p) =>
      (monthIndex(p.month) - monthIndex(points.first.month)).toDouble();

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

  /// Índice absoluto de mes (año·12 + mes) para comparar/restar meses sin enredos
  /// de zona horaria.
  static int monthIndex(DateTime d) => d.year * 12 + d.month;
}
