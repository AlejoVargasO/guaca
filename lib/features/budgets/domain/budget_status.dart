import 'package:guaca/core/money/money.dart';

/// Nivel del semáforo de un presupuesto. Umbrales del informe (§5.3/§11): 60% y
/// 85%. Separamos "casi al tope" (rojo) de "sobregiro" (rojo + aviso fuerte)
/// para que el mensaje sea claro, aunque compartan el rojo del semáforo de tres
/// colores.
enum BudgetLevel { ok, warning, danger, over }

/// Deriva el nivel a partir de la fracción gastada/límite. Es la **única fuente**
/// de los umbrales 60/85: la usan tanto el estado por categoría como el total
/// del encabezado, para que no se desincronicen.
BudgetLevel budgetLevelFor(double fraction) => switch (fraction) {
      _ when fraction > 1.0 => BudgetLevel.over,
      _ when fraction >= 0.85 => BudgetLevel.danger,
      _ when fraction >= 0.60 => BudgetLevel.warning,
      _ => BudgetLevel.ok,
    };

/// Combina el límite presupuestado de una categoría en un mes con su gasto real,
/// y deriva el estado del semáforo. Es lógica pura (sin Flutter): el color, el
/// ícono y el texto del nivel viven en presentación (`budget_format.dart`).
class BudgetStatus {
  final int categoryId;
  final String categoryName;
  final String categoryIcon; // clave de ícono (ver category_icons.dart)
  final int categoryColor; // ARGB
  final bool categoryArchived;
  final Money limit;
  final Money spent;

  const BudgetStatus({
    required this.categoryId,
    required this.categoryName,
    required this.categoryIcon,
    required this.categoryColor,
    required this.categoryArchived,
    required this.limit,
    required this.spent,
  });

  /// Lo que queda (negativo si hay sobregiro).
  Money get remaining => limit - spent;

  /// Cuánto se pasó del límite (positivo solo si hay sobregiro).
  Money get overspent => spent - limit;

  bool get isOverBudget => spent > limit;

  /// Fracción gastada [0..∞). El límite siempre es > 0 (regla de negocio: un
  /// presupuesto de 0 no existe, es "sin presupuesto"); el guard evita dividir
  /// por cero por si acaso.
  double get fraction => limit.isZero ? 1 : spent.pesos / limit.pesos;

  /// Para la barra de progreso: nunca pasa de 1 (el sobregiro se comunica aparte).
  double get progress => fraction.clamp(0.0, 1.0);

  BudgetLevel get level => budgetLevelFor(fraction);
}

/// Resumen del estado de los presupuestos del mes para el Dashboard: el caso
/// más crítico (más cerca del tope o ya en sobregiro) y cuántos están en alerta.
class BudgetHighlight {
  final BudgetStatus worst;
  final int alertCount;

  const BudgetHighlight({required this.worst, required this.alertCount});
}
