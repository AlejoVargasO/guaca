import 'package:intl/intl.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/notifications/notification_service.dart';
import 'package:guaca/features/budgets/data/budget_repository.dart';
import 'package:guaca/features/budgets/domain/budget_status.dart';

/// Nivel de aviso según lo gastado vs el tope: 'over', 'danger' o `null` (no
/// molestar por debajo del 85%). Deriva del MISMO `budgetLevelFor` que el
/// semáforo en pantalla, para que ambos coincidan en el borde exacto del 100%
/// (antes la alerta usaba `>=1.0` y el semáforo `>1.0` → veredictos opuestos al
/// gastar justo el tope). Hallazgo N14. Función pura (testeable).
String? budgetAlertLevel(int spent, int limit) {
  if (limit <= 0) return null;
  return switch (budgetLevelFor(spent / limit)) {
    BudgetLevel.over => 'over',
    BudgetLevel.danger => 'danger',
    BudgetLevel.ok || BudgetLevel.warning => null,
  };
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
    final fraction = status.spent / status.limit;

    // Si el gasto BAJÓ (editar/borrar) y ya no aplica un nivel, limpia sus claves
    // para que volver a cruzarlo re-avise (antes el aviso quedaba silenciado toda
    // la sesión). Hallazgo N15.
    final overKey = '$year-$month-$categoryId-over';
    final dangerKey = '$year-$month-$categoryId-danger';
    if (level == null) {
      _sent..remove(overKey)..remove(dangerKey);
      return;
    }
    if (level == 'danger') {
      _sent.remove(overKey); // si vuelve a pasar del 100%, que re-avise
    }

    final key = '$year-$month-$categoryId-$level';
    if (_sent.contains(key)) return;
    _sent.add(key);

    // Período correcto: si el gasto se fechó en otro mes, no decir "este mes"
    // (hallazgo N41). Porcentaje con floor para no mostrar "100%" en un aviso que
    // NO es de sobregiro (p. ej. 99,5% → 99%). Hallazgo N42.
    final now = DateTime.now();
    final period = (year == now.year && month == now.month)
        ? 'este mes'
        : 'en ${DateFormat.MMMM('es').format(DateTime(year, month))}';
    final pct = (fraction * 100).floor();
    final title =
        level == 'over' ? 'Te pasaste del presupuesto' : 'Ojo con tu presupuesto';
    final body = level == 'over'
        ? 'Llevas ${Money(status.spent).format()} en ${status.name} $period, '
            'por encima de tu tope de ${Money(status.limit).format()}.'
        : 'Vas en $pct% de tu tope de ${status.name} '
            '(${Money(status.spent).format()} de ${Money(status.limit).format()}).';

    await _notifications.show(id: key.hashCode & 0x7fffffff, title: title, body: body);
  }
}
