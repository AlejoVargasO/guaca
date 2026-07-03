/// Fondo de emergencia **autocalculado**: el colchón recomendado para Colombia es
/// cubrir varios meses de **gastos esenciales** (las categorías de cubo
/// "necesidad" del 50/30/20). Lógica pura, sin Flutter ni Drift.
class EmergencyFund {
  /// Promedio mensual de gastos esenciales (necesidades), en pesos. 0 si aún no
  /// hay datos suficientes (ver [hasNeedData]).
  final int monthlyNeed;

  /// Meses de cobertura objetivo (default 6; ajustable 3–12).
  final int months;

  /// Lo ya ahorrado (saldo de la cuenta de ahorro ligada, o la suma de todas las
  /// cuentas de ahorro si no hay una ligada).
  final int currentSaved;

  /// ¿Hay gastos de "necesidad" registrados para estimar el objetivo?
  final bool hasNeedData;

  const EmergencyFund({
    required this.monthlyNeed,
    required this.months,
    required this.currentSaved,
    required this.hasNeedData,
  });

  /// Meta en pesos = gasto esencial mensual × meses de cobertura.
  int get target => monthlyNeed * months;

  /// Cuánto falta para la meta (nunca negativo).
  int get remaining {
    final r = target - currentSaved;
    return r < 0 ? 0 : r;
  }

  /// Avance [0..1] para la barra. 0 si no hay meta (sin datos).
  double get progress =>
      target <= 0 ? 0 : (currentSaved / target).clamp(0.0, 1.0);

  /// ¿Ya está completo el fondo?
  bool get achieved => target > 0 && currentSaved >= target;

  /// Aporte mensual sugerido para completarlo en un año (gentil, no una orden).
  /// 0 si ya está logrado o no hay meta.
  int get suggestedMonthly {
    final r = remaining;
    if (r <= 0) return 0;
    return (r / 12).ceil();
  }
}

/// Promedio de gastos esenciales, contando solo los meses PASADOS con gasto
/// > 0. El mes en curso ([currentMonth]) queda FUERA del promedio: los gastos
/// gotean durante el mes y un mes recién empezado (un mercado el día 2) diluía
/// la meta hasta ~1/3 y podía marcar "fondo completo" en falso (auditoría
/// final L20) — a diferencia del ingreso derivado, cuyo guard `> 0` sí
/// protege porque el ingreso llega completo de una vez. Solo si NINGÚN mes
/// pasado tiene datos, el mes en curso sirve de estimación provisional (el
/// usuario nuevo igual ve una meta). `null` si no hay dato alguno.
int? averageMonthlyNeed(Iterable<int> pastMonths, {int currentMonth = 0}) {
  final withData = pastMonths.where((n) => n > 0).toList();
  if (withData.isEmpty) {
    return currentMonth > 0 ? currentMonth : null;
  }
  final sum = withData.fold<int>(0, (a, b) => a + b);
  return (sum / withData.length).round();
}
