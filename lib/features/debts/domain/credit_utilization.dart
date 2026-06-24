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

/// Cupo disponible (cupo − saldo rotativo − pendiente de compras a cuotas).
/// `null` si no se capturó el cupo. Puede ser negativo (sobrecupo); se reporta tal
/// cual. [installmentDebt] = Σ pendiente de los planes a cuotas de la tarjeta
/// (N36/N37 Etapa 3): una compra a cuotas ocupa cupo por su pendiente, aunque no
/// suma al saldo rotativo.
int? availableCupo(Credit c, {int installmentDebt = 0}) {
  final limit = c.creditLimit;
  if (limit == null) return null;
  return limit - c.currentBalance - installmentDebt;
}

/// Fracción de utilización del cupo [0..∞). `null` si no hay cupo capturado (o es
/// 0, para no dividir por cero). La deuda efectiva = saldo rotativo +
/// [installmentDebt] (pendiente de compras a cuotas), para que el semáforo refleje
/// el cupo realmente ocupado.
double? cupoUtilization(Credit c, {int installmentDebt = 0}) {
  final limit = c.creditLimit;
  if (limit == null || limit <= 0) return null;
  return (c.currentBalance + installmentDebt) / limit;
}
