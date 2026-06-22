import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/notifications/notification_service.dart';
import 'package:guaca/features/budgets/data/budget_repository.dart';

/// Nivel de aviso según lo gastado vs el tope: 'over' (>=100%), 'danger'
/// (>=85%) o `null` (no molestar por debajo del 85%). Función pura (testeable).
String? budgetAlertLevel(int spent, int limit) {
  if (limit <= 0) return null;
  final fraction = spent / limit;
  if (fraction >= 1.0) return 'over';
  if (fraction >= 0.85) return 'danger';
  return null;
}

/// Dispara la notificación "te avisamos cuando te acerques" del presupuesto:
/// tras registrar un gasto, si su categoría cruza el 85% (o el 100%) del tope
/// del mes, lanza un aviso. Cumple la promesa del copy de Presupuesto.
///
/// Deduplica por (mes, categoría, nivel) en memoria para no repetir el aviso en
/// cada gasto posterior dentro del mismo umbral durante la sesión.
class BudgetAlertService {
  final BudgetRepository _budgets;
  final NotificationService _notifications;
  final Set<String> _sent = {};

  BudgetAlertService(this._budgets, this._notifications);

  Future<void> onExpenseRecorded({
    required int? categoryId,
    required DateTime date,
  }) async {
    if (categoryId == null) return;
    final year = date.year;
    final month = date.month;
    final status = await _budgets.statusFor(categoryId, year, month);
    if (status == null || status.limit <= 0) return;

    final level = budgetAlertLevel(status.spent, status.limit);
    if (level == null) return;
    final fraction = status.spent / status.limit;

    final key = '$year-$month-$categoryId-$level';
    if (_sent.contains(key)) return;
    _sent.add(key);

    final pct = (fraction * 100).round();
    final title =
        level == 'over' ? 'Te pasaste del presupuesto' : 'Ojo con tu presupuesto';
    final body = level == 'over'
        ? 'Llevas ${Money(status.spent).format()} en ${status.name} este mes, '
            'por encima de tu tope de ${Money(status.limit).format()}.'
        : 'Vas en $pct% de tu tope de ${status.name} '
            '(${Money(status.spent).format()} de ${Money(status.limit).format()}).';

    await _notifications.show(id: key.hashCode & 0x7fffffff, title: title, body: body);
  }
}
