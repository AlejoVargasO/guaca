import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/recurring/data/recurring_rule_repository.dart';
import 'package:guaca/features/recurring/domain/recurrence_schedule.dart';
import 'package:guaca/features/transactions/data/transaction_repository.dart';

/// Resultado de la confirmación manual de una ocurrencia ([RecurringEngineService.registerOnce]).
enum RegisterOnceResult {
  /// Se creó el movimiento y la regla avanzó.
  created,

  /// Otra confirmación (doble tap, carrera) ya había avanzado la regla: no se
  /// creó nada.
  alreadyExecuted,

  /// El vencimiento superó la fecha de fin: la regla quedó pausada sin crear
  /// movimiento.
  pastEndDate,

  /// La cuenta de la regla está archivada: registrar movería dinero invisible
  /// (los movimientos de cuentas archivadas no se muestran). No se creó nada
  /// ni se avanzó la regla.
  accountArchived,

  /// La tarjeta de la regla ya no existe (defensivo: borrar una tarjeta con
  /// pagos fijos está bloqueado, pero un respaldo restaurado podría traer la
  /// regla sin su tarjeta). No se creó nada ni se avanzó la regla.
  creditMissing,
}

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
  final AppDatabase _db;

  /// Gancho **accesorio** que se invoca tras materializar cada GASTO (no los
  /// ingresos), con su categoría y fecha: el provider lo cablea al aviso de
  /// presupuesto/gustos, que antes solo sonaba con gastos manuales — las
  /// suscripciones en piloto automático cruzaban el tope en silencio (review
  /// Slice 5). Nullable: los tests del motor no lo necesitan. No debe lanzar
  /// (quien lo cablea lo envuelve en try/catch): el movimiento ya quedó
  /// commiteado y el aviso es secundario.
  final Future<void> Function(int? categoryId, DateTime date)? onExpenseCreated;

  RecurringEngineService(
    this._rules,
    this._transactions,
    this._db, {
    this.onExpenseCreated,
  });

  /// Pasada en curso, si la hay. Boot y resume pueden invocar el barrido casi a
  /// la vez (el diálogo de permisos o el bloqueo de app pausan/reanudan la
  /// actividad durante el arranque); sin esto, la segunda leería los mismos
  /// `nextDueDate` viejos y **duplicaría** cada ocurrencia. La segunda llamada
  /// espera el mismo Future en vez de re-correr (mismo patrón que
  /// `CardFeeService._inFlight`, auditoría final).
  Future<int>? _inFlight;

  /// Procesa las reglas auto-registrables vencidas a [today]. Por cada regla
  /// materializa **todas** sus ocurrencias atrasadas (una por periodo perdido,
  /// cada una fechada en su propio vencimiento), no solo la última. Devuelve
  /// cuántos movimientos creó. Serializado: dos llamadas solapadas comparten
  /// una sola pasada.
  Future<int> runDueAutoRegistrations({required DateTime today}) {
    return _inFlight ??= _run(
      today: today,
    ).whenComplete(() => _inFlight = null);
  }

  Future<int> _run({required DateTime today}) async {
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
  /// antiguo). Respeta `endDate` y un tope de seguridad, y persiste el nuevo
  /// calendario (próximo vencimiento futuro + última ejecución). Devuelve
  /// cuántos movimientos creó.
  ///
  /// Atómico: el catch-up completo Y el avance de la regla commitean juntos en
  /// UNA transacción (mismo patrón que `CardFeeService`). Si el proceso muere a
  /// mitad se revierte TODO: no quedan movimientos commiteados con la regla sin
  /// avanzar, que se re-materializarían al reabrir duplicando dinero.
  /// `createTransaction` anida como savepoint.
  Future<int> _materializeAll(
    RecurringRule rule, {
    required DateTime cutoff,
  }) async {
    final endDate = rule.endDate == null
        ? null
        : DateTime(rule.endDate!.year, rule.endDate!.month, rule.endDate!.day);
    var occ = DateTime(
      rule.nextDueDate.year,
      rule.nextDueDate.month,
      rule.nextDueDate.day,
    );
    DateTime? lastExecuted;
    var created = 0;
    // El gancho del aviso va FUERA de la transacción (toca queries de
    // presupuesto y el plugin de notificaciones): se acumulan las fechas y se
    // dispara tras el commit, cuando los movimientos ya son definitivos.
    final expenseDates = <DateTime>[];
    await _db.transaction(() async {
      var guard = 0;
      while (!occ.isAfter(cutoff) &&
          (endDate == null || !occ.isAfter(endDate)) &&
          guard < 600) {
        await _transactions.createTransaction(
          type: rule.type,
          amount: rule.amount,
          // Fuente de la regla: cuenta o tarjeta (v18). createTransaction ya
          // sabe de gastos con tarjeta (sube su deuda, N36/N37).
          accountId: rule.accountId,
          creditId: rule.creditId,
          categoryId: rule.categoryId,
          date: occ,
          note: 'Recurrente: ${rule.name}',
        );
        if (rule.type == TransactionType.expense) {
          expenseDates.add(occ);
        }
        lastExecuted = occ;
        created++;
        occ = computeNextDueDate(
          frequency: rule.frequency,
          dayOfMonth: rule.dayOfMonth,
          from: occ,
        );
        guard++;
      }
      final deactivate = endDate != null && occ.isAfter(endDate);
      await _rules.reschedule(
        id: rule.id,
        nextDueDate: occ,
        lastExecutedDate:
            lastExecuted ?? rule.lastExecutedDate ?? rule.nextDueDate,
        isActive: !deactivate,
      );
    });
    for (final date in expenseDates) {
      await onExpenseCreated?.call(rule.categoryId, date);
    }
    return created;
  }

  /// Materializa UNA ocurrencia (confirmación manual "un toque" desde la UI:
  /// "Sí, ya lo pagué"): crea el movimiento fechado en el vencimiento cubierto y
  /// avanza la regla al próximo. Devuelve qué pasó, para que la UI no diga
  /// "Registrado" cuando no se creó nada.
  ///
  /// Avanza la regla antes de crear: si algo falla en medio, se pierde una
  /// ocurrencia (raro) en vez de duplicar un movimiento. El avance usa
  /// concurrencia optimista ([RecurringRuleRepository.markExecuted] solo escribe
  /// si `nextDueDate` no cambió): un doble tap o una carrera con el motor no
  /// crean el movimiento dos veces.
  Future<RegisterOnceResult> registerOnce(
    RecurringRule rule, {
    required DateTime today,
  }) async {
    final occurrenceDate = DateTime(
      rule.nextDueDate.year,
      rule.nextDueDate.month,
      rule.nextDueDate.day,
    );
    final endDate = rule.endDate == null
        ? null
        : DateTime(rule.endDate!.year, rule.endDate!.month, rule.endDate!.day);
    if (endDate != null && occurrenceDate.isAfter(endDate)) {
      await _rules.setActive(rule.id, false);
      return RegisterOnceResult.pastEndDate;
    }
    // Guard de fuente ANTES de avanzar la regla (no quemar la ocurrencia):
    // con cuenta archivada el movimiento quedaría invisible y su saldo
    // cambiaría en silencio; con tarjeta borrada (solo posible vía un respaldo
    // raro) el createTransaction reventaría después de avanzar.
    if (rule.creditId != null) {
      final credit = await (_db.select(
        _db.credits,
      )..where((c) => c.id.equals(rule.creditId!))).getSingleOrNull();
      if (credit == null) return RegisterOnceResult.creditMissing;
    } else {
      final account = await (_db.select(
        _db.accounts,
      )..where((a) => a.id.equals(rule.accountId!))).getSingleOrNull();
      if (account == null || account.archived) {
        return RegisterOnceResult.accountArchived;
      }
    }
    final advanced = await _rules.markExecuted(rule, today: today);
    if (advanced == 0) return RegisterOnceResult.alreadyExecuted;
    await _transactions.createTransaction(
      type: rule.type,
      amount: rule.amount,
      accountId: rule.accountId,
      creditId: rule.creditId,
      categoryId: rule.categoryId,
      date: occurrenceDate,
      note: 'Recurrente: ${rule.name}',
    );
    if (rule.type == TransactionType.expense) {
      await onExpenseCreated?.call(rule.categoryId, occurrenceDate);
    }
    return RegisterOnceResult.created;
  }
}
