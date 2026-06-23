import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/money/money.dart';

/// Meses (≥1) entre [today] y [deadline]. Si la fecha ya pasó, devuelve 1 (toca
/// completarla ya, no dividimos por cero ni negativo).
int monthsUntil(DateTime today, DateTime deadline) {
  final m = (deadline.year - today.year) * 12 + (deadline.month - today.month);
  return m < 1 ? 1 : m;
}

/// Horizonte (en meses) para repartir el aporte sugerido: la fecha límite si la
/// hay, o 12 meses por defecto.
int goalHorizonMonths(Goal goal, DateTime today) =>
    goal.deadline == null ? 12 : monthsUntil(today, goal.deadline!);

/// Estado de una meta de ahorro: cuánto llevas (saldo de la cuenta de ahorro
/// ligada) frente al objetivo, con el aporte mensual sugerido. Lógica pura.
class GoalProgress {
  final Goal goal;

  /// Lo ahorrado = saldo de la cuenta de ahorro ligada (0 si no hay o no aplica).
  final int saved;

  /// Meses para repartir el faltante (de la fecha límite, o 12 por defecto).
  final int horizonMonths;

  const GoalProgress({
    required this.goal,
    required this.saved,
    required this.horizonMonths,
  });

  int get target => goal.targetAmount;
  bool get hasDeadline => goal.deadline != null;

  /// Cuánto falta (nunca negativo).
  int get remaining {
    final r = target - saved;
    return r < 0 ? 0 : r;
  }

  /// Avance [0..1] para la barra.
  double get progress => target <= 0 ? 0 : (saved / target).clamp(0.0, 1.0);

  bool get achieved => target > 0 && saved >= target;

  /// Aporte mensual sugerido para llegar a la meta dentro del horizonte. 0 si ya
  /// está lograda.
  int get suggestedMonthly {
    final r = remaining;
    if (r <= 0) return 0;
    final h = horizonMonths < 1 ? 1 : horizonMonths;
    return (r / h).ceil();
  }

  /// Resumen textual para lectores de pantalla (la barra de progreso no se
  /// anuncia sola). Lo comparten la tarjeta del Inicio y la pantalla de metas.
  String get a11yLabel => achieved
      ? '${goal.name}: meta cumplida, ${Money(target).format()}.'
      : '${goal.name}: llevas ${Money(saved).format()} de '
          '${Money(target).format()}, te faltan ${Money(remaining).format()}.';
}
