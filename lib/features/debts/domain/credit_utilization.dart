import 'package:guaca/core/database/app_database.dart';

/// Nivel de utilización del cupo de una tarjeta. Umbrales de buenas prácticas de
/// puntaje crediticio en Colombia (Datacrédito): por debajo del **30%** es ideal,
/// **30–50%** conviene vigilar, por **encima del 50%** pesa en el puntaje.
enum CupoLevel { low, medium, high }

/// Deriva el nivel a partir de la fracción usada del cupo. Única fuente de los
/// umbrales 30/50 (para que el color y el texto no se desincronicen).
CupoLevel cupoLevelFor(double fraction) => switch (fraction) {
      _ when fraction > 0.50 => CupoLevel.high,
      _ when fraction >= 0.30 => CupoLevel.medium,
      _ => CupoLevel.low,
    };

/// Cupo disponible (cupo − saldo). `null` si no se capturó el cupo. Puede ser
/// negativo (sobrecupo); se reporta tal cual.
int? availableCupo(Credit c) {
  final limit = c.creditLimit;
  if (limit == null) return null;
  return limit - c.currentBalance;
}

/// Fracción de utilización del cupo [0..∞). `null` si no hay cupo capturado (o es
/// 0, para no dividir por cero).
double? cupoUtilization(Credit c) {
  final limit = c.creditLimit;
  if (limit == null || limit <= 0) return null;
  return c.currentBalance / limit;
}
