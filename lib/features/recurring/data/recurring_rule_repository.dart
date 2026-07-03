import 'package:drift/drift.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/recurring_rules_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/recurring/domain/recurrence_schedule.dart';

/// Acceso a datos de las reglas de recurrencia (pagos/ingresos que se repiten).
///
/// El repositorio NO crea movimientos ni toca saldos: eso es responsabilidad de
/// `TransactionRepository` (única ruta que ajusta saldos atómicamente). Aquí solo
/// vive el ciclo de la regla: alta/edición, detección de vencidas y avance del
/// `nextDueDate` al ejecutarse.
class RecurringRuleRepository {
  final AppDatabase _db;

  RecurringRuleRepository(this._db);

  /// Reglas activas cuya cuenta NO esté archivada, de la más próxima a vencer
  /// a la más lejana. Reactivo (alimenta el resumen del Dashboard y los
  /// recordatorios). El filtro de archivado es el mismo de `dueAutoRegister`:
  /// una regla de cuenta archivada no debe contar como pendiente, inflar la
  /// previsión ni agendar recordatorios (auditoría final M8) — sigue visible
  /// en la pantalla de gestión vía [watchAllRules] para editarla/reasignarla.
  Stream<List<RecurringRule>> watchActiveRules() {
    final query = _db.select(_db.recurringRules).join([
      innerJoin(
        _db.accounts,
        _db.accounts.id.equalsExp(_db.recurringRules.accountId),
      ),
    ])
      ..where(_db.recurringRules.isActive.equals(true) &
          _db.accounts.archived.equals(false))
      ..orderBy([OrderingTerm.asc(_db.recurringRules.nextDueDate)]);
    return query.map((row) => row.readTable(_db.recurringRules)).watch();
  }

  /// Todas las reglas (activas e inactivas), para la pantalla de gestión.
  Stream<List<RecurringRule>> watchAllRules() {
    return (_db.select(_db.recurringRules)
          ..orderBy([
            // Activas primero (true ordena después de false → desc), luego por
            // proximidad del próximo vencimiento.
            (r) => OrderingTerm.desc(r.isActive),
            (r) => OrderingTerm.asc(r.nextDueDate),
          ]))
        .watch();
  }

  /// Reglas activas ya vencidas a [today] (medianoche): `nextDueDate <= today`,
  /// excluyendo cuentas archivadas (mismo criterio que [watchActiveRules]).
  /// Insumo del resumen "pendientes" del Dashboard y del proveedor diario.
  Future<List<RecurringRule>> dueAsOf(DateTime today) {
    final cutoff = DateTime(today.year, today.month, today.day);
    final query = _db.select(_db.recurringRules).join([
      innerJoin(
        _db.accounts,
        _db.accounts.id.equalsExp(_db.recurringRules.accountId),
      ),
    ])
      ..where(_db.recurringRules.isActive.equals(true) &
          _db.recurringRules.nextDueDate.isSmallerOrEqualValue(cutoff) &
          // No vencida si su vencimiento ya pasó la fecha de fin.
          (_db.recurringRules.endDate.isNull() |
              _db.recurringRules.nextDueDate
                  .isSmallerOrEqual(_db.recurringRules.endDate)) &
          _db.accounts.archived.equals(false));
    return query.map((row) => row.readTable(_db.recurringRules)).get();
  }

  /// Reglas vencidas en modo **auto-registro**, cuya cuenta NO esté archivada
  /// (mismo criterio "solo cuentas activas" del resto de la app). Insumo del
  /// motor que materializa movimientos automáticamente. El filtro de archivado va
  /// en SQL vía join, como en el resto de las lecturas.
  Future<List<RecurringRule>> dueAutoRegister(DateTime today) {
    final cutoff = DateTime(today.year, today.month, today.day);
    final query = _db.select(_db.recurringRules).join([
      innerJoin(
        _db.accounts,
        _db.accounts.id.equalsExp(_db.recurringRules.accountId),
      ),
    ])
      ..where(_db.recurringRules.isActive.equals(true) &
          _db.recurringRules.autoRegister.equals(true) &
          _db.recurringRules.nextDueDate.isSmallerOrEqualValue(cutoff) &
          (_db.recurringRules.endDate.isNull() |
              _db.recurringRules.nextDueDate
                  .isSmallerOrEqual(_db.recurringRules.endDate)) &
          _db.accounts.archived.equals(false))
      ..orderBy([OrderingTerm.asc(_db.recurringRules.nextDueDate)]);
    return query.map((row) => row.readTable(_db.recurringRules)).get();
  }

  /// Crea una regla. El `nextDueDate` inicial = [startDate] (medianoche): el
  /// primer vencimiento es la fecha de inicio que eligió el usuario. Devuelve el id.
  Future<int> createRule({
    required String name,
    required TransactionType type,
    required int amount,
    int? categoryId,
    required int accountId,
    required RecurringFrequency frequency,
    int? dayOfMonth,
    required DateTime startDate,
    DateTime? endDate,
    bool autoRegister = false,
  }) {
    final start = DateTime(startDate.year, startDate.month, startDate.day);
    // Mismo guard `pastEnd` de updateRule: una regla cuyo inicio ya supera la
    // fecha de fin nace pausada (si no, quedaría un zombi que muestra
    // vencimiento y botón de confirmar pero jamás crea movimiento).
    final pastEnd = endDate != null &&
        start.isAfter(DateTime(endDate.year, endDate.month, endDate.day));
    return _db.into(_db.recurringRules).insert(
          RecurringRulesCompanion.insert(
            name: name,
            type: type,
            amount: amount,
            categoryId: Value(categoryId),
            accountId: accountId,
            frequency: frequency,
            dayOfMonth: Value(dayOfMonth),
            startDate: start,
            endDate: Value(endDate),
            autoRegister: Value(autoRegister),
            nextDueDate: start,
            isActive: Value(!pastEnd),
          ),
        );
  }

  /// Edita los campos de una regla. Recalcula `nextDueDate` desde [startDate]
  /// (el usuario puede haber cambiado fecha/frecuencia/día), salvo que se
  /// pase [nextDueDate] explícito.
  Future<void> updateRule({
    required int id,
    required String name,
    required TransactionType type,
    required int amount,
    int? categoryId,
    required int accountId,
    required RecurringFrequency frequency,
    int? dayOfMonth,
    required DateTime startDate,
    DateTime? endDate,
    required bool isActive,
    required bool autoRegister,
    DateTime? nextDueDate,
  }) async {
    final start = DateTime(startDate.year, startDate.month, startDate.day);
    var effectiveNext = nextDueDate ?? start;
    if (nextDueDate == null) {
      // Defensa contra el re-fechado al pasado (auditoría final H4): si la
      // regla ya ejecutó ocurrencias, un caller que no pase el calendario vivo
      // no debe retroceder el próximo vencimiento a antes de la última
      // ejecución — el motor re-materializaría ocurrencias YA registradas
      // (dinero duplicado). Se clampa al primer vencimiento posterior.
      final current = await (_db.select(_db.recurringRules)
            ..where((r) => r.id.equals(id)))
          .getSingleOrNull();
      final lastExecuted = current?.lastExecutedDate;
      if (lastExecuted != null && !effectiveNext.isAfter(lastExecuted)) {
        effectiveNext = advancePastDate(
          frequency: frequency,
          dayOfMonth: dayOfMonth,
          from: effectiveNext,
          after: lastExecuted,
        );
      }
    }
    // Si el (nuevo) próximo vencimiento ya supera la fecha de fin, la regla queda
    // fuera de rango → se desactiva (no debe volver a vencer ni generar avisos).
    final pastEnd = endDate != null &&
        effectiveNext
            .isAfter(DateTime(endDate.year, endDate.month, endDate.day));
    await (_db.update(_db.recurringRules)..where((r) => r.id.equals(id))).write(
      RecurringRulesCompanion(
        name: Value(name),
        type: Value(type),
        amount: Value(amount),
        categoryId: Value(categoryId),
        accountId: Value(accountId),
        frequency: Value(frequency),
        dayOfMonth: Value(dayOfMonth),
        startDate: Value(start),
        endDate: Value(endDate),
        isActive: Value(isActive && !pastEnd),
        autoRegister: Value(autoRegister),
        nextDueDate: Value(effectiveNext),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> setActive(int id, bool active) {
    return (_db.update(_db.recurringRules)..where((r) => r.id.equals(id))).write(
      RecurringRulesCompanion(
        isActive: Value(active),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  Future<void> deleteRule(int id) {
    return (_db.delete(_db.recurringRules)..where((r) => r.id.equals(id))).go();
  }

  /// Marca una regla como ejecutada a [today]: deja `lastExecutedDate` en el
  /// vencimiento que se acaba de cubrir (el `nextDueDate` actual) y **avanza**
  /// `nextDueDate` al primer vencimiento futuro (saltando los perdidos, sin
  /// generar movimientos atrasados). Desactiva la regla si el nuevo vencimiento
  /// supera `endDate`. Atómico.
  ///
  /// Concurrencia optimista: solo escribe si el `nextDueDate` guardado sigue
  /// siendo el de [rule]. Devuelve las filas afectadas — **0 significa que otra
  /// confirmación ya avanzó la regla** (doble tap, carrera con el motor) y el
  /// caller NO debe crear el movimiento (auditoría final H3).
  ///
  /// IMPORTANTE: NO crea el movimiento; quien llama (el motor o la UI de
  /// confirmación) crea la `Transaction` vía `TransactionRepository` y luego
  /// invoca esto. El orden recomendado es avanzar la regla y después crear el
  /// movimiento, para que un fallo intermedio no duplique el registro.
  Future<int> markExecuted(RecurringRule rule, {required DateTime today}) {
    final next = advancePastDate(
      frequency: rule.frequency,
      dayOfMonth: rule.dayOfMonth,
      from: rule.nextDueDate,
      after: today,
    );
    final deactivate = rule.endDate != null && next.isAfter(rule.endDate!);
    return (_db.update(_db.recurringRules)
          ..where((r) =>
              r.id.equals(rule.id) &
              r.nextDueDate.equals(rule.nextDueDate)))
        .write(
      RecurringRulesCompanion(
        lastExecutedDate: Value(rule.nextDueDate),
        nextDueDate: Value(next),
        isActive: Value(!deactivate),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Fija explícitamente el calendario de una regla. Lo usa el motor de
  /// auto-registro cuando materializa **varias** ocurrencias atrasadas en una
  /// pasada: calcula el nuevo [nextDueDate] (primer futuro) y el
  /// [lastExecutedDate] (última ocurrencia cubierta) y los persiste de una vez.
  Future<void> reschedule({
    required int id,
    required DateTime nextDueDate,
    required DateTime lastExecutedDate,
    required bool isActive,
  }) {
    return (_db.update(_db.recurringRules)..where((r) => r.id.equals(id))).write(
      RecurringRulesCompanion(
        nextDueDate: Value(nextDueDate),
        lastExecutedDate: Value(lastExecutedDate),
        isActive: Value(isActive),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }
}
