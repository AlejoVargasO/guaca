import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/recurring/data/recurring_rule_repository.dart';
import 'package:guaca/features/recurring/domain/recurrence_schedule.dart';
import 'package:guaca/features/transactions/data/transaction_repository.dart';

/// Motor diario de recurrencias: materializa los movimientos de las reglas
/// vencidas en modo **auto-registro**. Se invoca al abrir/retomar la app.
///
/// Delega SIEMPRE en [TransactionRepository.createTransaction] (única ruta que
/// ajusta el saldo de la cuenta e invierte el signo de las tarjetas); nunca
/// inserta el movimiento a mano. Las reglas en modo "recordatorio" NO se tocan
/// aquí: las agenda el servicio de notificaciones y las confirma el usuario.
class RecurringEngineService {
  final RecurringRuleRepository _rules;
  final TransactionRepository _transactions;

  /// Gancho **accesorio** que se invoca tras materializar cada GASTO (no los
  /// ingresos), con su categoría y fecha: el provider lo cablea al aviso de
  /// presupuesto/gustos, que antes solo sonaba con gastos manuales — las
  /// suscripciones en piloto automático cruzaban el tope en silencio (review
  /// Slice 5). Nullable: los tests del motor no lo necesitan. No debe lanzar
  /// (quien lo cablea lo envuelve en try/catch): el movimiento ya quedó
  /// commiteado y el aviso es secundario.
  final Future<void> Function(int? categoryId, DateTime date)?
      onExpenseCreated;

  RecurringEngineService(this._rules, this._transactions,
      {this.onExpenseCreated});

  /// Procesa las reglas auto-registrables vencidas a [today]. Por cada regla
  /// materializa **todas** sus ocurrencias atrasadas (una por periodo perdido,
  /// cada una fechada en su propio vencimiento), no solo la última. Devuelve
  /// cuántos movimientos creó.
  Future<int> runDueAutoRegistrations({required DateTime today}) async {
    final cutoff = DateTime(today.year, today.month, today.day);
    final due = await _rules.dueAutoRegister(today);
    var created = 0;
    for (final rule in due) {
      // Las transferencias recurrentes no se soportan en esta versión.
      if (rule.type == TransactionType.transfer) continue;
      created += await _materializeAll(rule, cutoff: cutoff);
    }
    return created;
  }

  /// Crea cada ocurrencia de [rule] con vencimiento `<= cutoff`, fechada en su
  /// propio vencimiento (no se pierden periodos ni se fecha todo en el más
  /// antiguo). Avanza un paso por ocurrencia, respeta `endDate` y un tope de
  /// seguridad, y persiste el nuevo calendario (próximo vencimiento futuro +
  /// última ejecución). Devuelve cuántos movimientos creó.
  Future<int> _materializeAll(RecurringRule rule, {required DateTime cutoff}) async {
    final endDate = rule.endDate == null
        ? null
        : DateTime(rule.endDate!.year, rule.endDate!.month, rule.endDate!.day);
    var occ = DateTime(
        rule.nextDueDate.year, rule.nextDueDate.month, rule.nextDueDate.day);
    DateTime? lastExecuted;
    var created = 0;
    var guard = 0;
    while (!occ.isAfter(cutoff) &&
        (endDate == null || !occ.isAfter(endDate)) &&
        guard < 600) {
      await _transactions.createTransaction(
        type: rule.type,
        amount: rule.amount,
        accountId: rule.accountId,
        categoryId: rule.categoryId,
        date: occ,
        note: 'Recurrente: ${rule.name}',
      );
      if (rule.type == TransactionType.expense) {
        await onExpenseCreated?.call(rule.categoryId, occ);
      }
      lastExecuted = occ;
      created++;
      occ = computeNextDueDate(
          frequency: rule.frequency, dayOfMonth: rule.dayOfMonth, from: occ);
      guard++;
    }
    final deactivate = endDate != null && occ.isAfter(endDate);
    await _rules.reschedule(
      id: rule.id,
      nextDueDate: occ,
      lastExecutedDate: lastExecuted ?? rule.lastExecutedDate ?? rule.nextDueDate,
      isActive: !deactivate,
    );
    return created;
  }

  /// Materializa UNA ocurrencia (confirmación manual "un toque" desde la UI:
  /// "Sí, ya lo pagué"): crea el movimiento fechado en el vencimiento cubierto y
  /// avanza la regla al próximo. Si ese vencimiento ya superó `endDate`, solo
  /// desactiva la regla (no crea movimiento fuera de rango).
  ///
  /// Avanza la regla antes de crear: si algo falla en medio, se pierde una
  /// ocurrencia (raro) en vez de duplicar un movimiento.
  Future<void> registerOnce(RecurringRule rule, {required DateTime today}) async {
    final occurrenceDate = DateTime(
        rule.nextDueDate.year, rule.nextDueDate.month, rule.nextDueDate.day);
    final endDate = rule.endDate == null
        ? null
        : DateTime(rule.endDate!.year, rule.endDate!.month, rule.endDate!.day);
    if (endDate != null && occurrenceDate.isAfter(endDate)) {
      await _rules.setActive(rule.id, false);
      return;
    }
    await _rules.markExecuted(rule, today: today);
    await _transactions.createTransaction(
      type: rule.type,
      amount: rule.amount,
      accountId: rule.accountId,
      categoryId: rule.categoryId,
      date: occurrenceDate,
      note: 'Recurrente: ${rule.name}',
    );
    if (rule.type == TransactionType.expense) {
      await onExpenseCreated?.call(rule.categoryId, occurrenceDate);
    }
  }
}
