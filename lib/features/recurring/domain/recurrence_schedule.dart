import 'package:guaca/core/database/tables/recurring_rules_table.dart';

/// Último día del mes [year]-[month] (1–12). `DateTime(y, m+1, 0)` es el día 0
/// del mes siguiente = el último del mes pedido. Sirve para topar `dayOfMonth`
/// (día 31 en febrero → 28/29) y evitar el desbordamiento de `DateTime(2026, 2, 31)`
/// que en Dart se convierte silenciosamente en marzo.
int daysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

/// Calcula el **siguiente** vencimiento a partir de [from] según [frequency].
///
/// - `mensual`  → el mismo [dayOfMonth] del mes siguiente, topado al último día
///   del mes (si `dayOfMonth` es null, usa el día de [from]).
/// - `quincenal`→ [from] + 14 días.  `semanal` → [from] + 7 días.
/// - `anual`    → misma fecha el año siguiente (29-feb → 28-feb en año no bisiesto).
///
/// Función pura (sin BD ni reloj): se calcula sobre la fecha que se le pasa, así
/// es trivialmente testeable. Devuelve siempre la fecha a medianoche local.
DateTime computeNextDueDate({
  required RecurringFrequency frequency,
  int? dayOfMonth,
  required DateTime from,
}) {
  final base = DateTime(from.year, from.month, from.day);
  switch (frequency) {
    case RecurringFrequency.semanal:
      return base.add(const Duration(days: 7));
    case RecurringFrequency.quincenal:
      return base.add(const Duration(days: 14));
    case RecurringFrequency.mensual:
      final nextMonth = base.month == 12 ? 1 : base.month + 1;
      final nextYear = base.month == 12 ? base.year + 1 : base.year;
      final day = (dayOfMonth ?? base.day).clamp(
        1,
        daysInMonth(nextYear, nextMonth),
      );
      return DateTime(nextYear, nextMonth, day);
    case RecurringFrequency.anual:
      final day = base.day.clamp(1, daysInMonth(base.year + 1, base.month));
      return DateTime(base.year + 1, base.month, day);
  }
}

/// Avanza [from] aplicando [computeNextDueDate] hasta superar [after] (medianoche
/// local). Se usa para **saltar** vencimientos perdidos cuando la app no se abrió
/// (no se generan los movimientos atrasados, solo se reubica el próximo). Devuelve
/// la primera fecha estrictamente posterior a [after].
DateTime advancePastDate({
  required RecurringFrequency frequency,
  int? dayOfMonth,
  required DateTime from,
  required DateTime after,
}) {
  final cutoff = DateTime(after.year, after.month, after.day);
  var next = computeNextDueDate(
    frequency: frequency,
    dayOfMonth: dayOfMonth,
    from: from,
  );
  // Tope de seguridad: 600 iteraciones cubre con holgura cualquier hueco real
  // (más de 11 años de recurrencias semanales) sin riesgo de bucle infinito.
  var guard = 0;
  while (!next.isAfter(cutoff) && guard < 600) {
    next = computeNextDueDate(
      frequency: frequency,
      dayOfMonth: dayOfMonth,
      from: next,
    );
    guard++;
  }
  return next;
}

/// Próxima fecha en que cae el día-del-mes [dayOfMonth] (1–31) en/ después de
/// [from], topando al último día del mes. Sirve para derivar el vencimiento de
/// una tarjeta (`Credit.paymentDueDay`) que es un día del mes, no una fecha.
DateTime nextDayOfMonthOnOrAfter(int dayOfMonth, DateTime from) {
  final base = DateTime(from.year, from.month, from.day);
  final thisMonth = DateTime(
    base.year,
    base.month,
    dayOfMonth.clamp(1, daysInMonth(base.year, base.month)),
  );
  if (!thisMonth.isBefore(base)) return thisMonth;
  final nextMonth = base.month == 12 ? 1 : base.month + 1;
  final nextYear = base.month == 12 ? base.year + 1 : base.year;
  return DateTime(
    nextYear,
    nextMonth,
    dayOfMonth.clamp(1, daysInMonth(nextYear, nextMonth)),
  );
}
