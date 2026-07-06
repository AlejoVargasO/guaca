import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/recurring/domain/recurrence_schedule.dart';

/// Hora del día (local, America/Bogotá) a la que llegan los recordatorios.
const int reminderHour = 9;

/// Un recordatorio ya resuelto a (clave estable, texto, fecha/hora). La capa de
/// servicio solo lo traduce a una notificación; aquí no hay reloj ni plugin.
class PlannedReminder {
  /// Clave estable que decide el id de notificación (idempotencia al reagendar).
  /// Prefijos: `credit:` (fecha límite), `credit-cut:` (corte), `rule:`.
  final String key;
  final String title;
  final String body;
  final DateTime at;

  const PlannedReminder({
    required this.key,
    required this.title,
    required this.body,
    required this.at,
  });

  /// El payload del toque reusa la clave (deja listo navegar a la tarjeta/regla).
  String get payload => key;
}

/// Próxima fecha/hora (9:00 local) **estrictamente futura** en que cae el
/// día-del-mes [dayOfMonth] (1–31) de una tarjeta. Si la de este mes ya pasó,
/// salta al mes siguiente (topado a fin de mes). Función pura.
DateTime nextReminderAt(int dayOfMonth, DateTime now) {
  var due = nextDayOfMonthOnOrAfter(dayOfMonth, now);
  var at = DateTime(due.year, due.month, due.day, reminderHour);
  if (!at.isAfter(now)) {
    due = nextDayOfMonthOnOrAfter(dayOfMonth, due.add(const Duration(days: 1)));
    at = DateTime(due.year, due.month, due.day, reminderHour);
  }
  return at;
}

/// Decide **qué** recordatorios agendar a partir del estado actual. Función pura
/// (sin BD, reloj ni notificaciones) para testearla directamente; el servicio
/// solo itera el resultado y lo manda al plugin.
///
/// Por cada tarjeta de crédito activa programa hasta dos avisos valiosos:
///   - **fecha límite** (`paymentDueDay`): "págala a tiempo para no pagar mora";
///   - **corte** (`cutDay`): el día que factura, "paga el total antes de tu
///     próxima fecha límite para no pagar intereses" — refuerza la trampa del
///     pago mínimo. Solo se agenda si la tarjeta TIENE saldo (`currentBalance>0`)
///     y el corte no coincide con el día de pago (en una tarjeta en 0 sería una
///     falsa alarma).
/// Por cada recurrencia en modo recordatorio (no auto-registro) programa su 9:00
/// si aún es futura. Las tarjetas usan [nextReminderAt] (siempre futura), así que
/// no necesitan el filtro de "ya pasó".
List<PlannedReminder> planReminders({
  required List<Credit> credits,
  required List<RecurringRule> rules,
  required DateTime now,
}) {
  final out = <PlannedReminder>[];

  for (final c in credits) {
    if (c.type != CreditType.creditCard) continue;

    if (c.paymentDueDay != null) {
      out.add(
        PlannedReminder(
          key: 'credit:${c.id}',
          title: 'Pago de tu tarjeta ${c.name}',
          body:
              'Se acerca la fecha límite. Págala a tiempo para evitar intereses.',
          at: nextReminderAt(c.paymentDueDay!, now),
        ),
      );
    }

    // El aviso de corte solo tiene sentido si hay saldo que pagar en el corte:
    // en una tarjeta en $0 "paga el total" sería una falsa alarma cada mes. El
    // aviso de límite SÍ queda como respaldo aunque el saldo esté en 0. Y si el
    // día de corte coincide con el de pago (dato raro, sin validación cruzada),
    // se omite el de corte para no mandar dos avisos al mismo instante.
    if (c.cutDay != null &&
        c.currentBalance > 0 &&
        c.cutDay != c.paymentDueDay) {
      // "próxima fecha límite" desambigua el mes: cuando el corte precede al
      // límite (corta el 15, paga el 5 del mes SIGUIENTE), "día 5" a secas se
      // leería como el 5 que ya pasó.
      final body = c.paymentDueDay != null
          ? 'Tu tarjeta corta hoy. Paga el total antes de tu próxima fecha '
                'límite (día ${c.paymentDueDay}) para no pagar intereses.'
          : 'Tu tarjeta corta hoy. Paga el total antes de la fecha límite para '
                'no pagar intereses.';
      out.add(
        PlannedReminder(
          key: 'credit-cut:${c.id}',
          title: 'Corte de tu tarjeta ${c.name}',
          body: body,
          at: nextReminderAt(c.cutDay!, now),
        ),
      );
    }
  }

  for (final r in rules) {
    if (r.autoRegister) continue;
    final due = DateTime(
      r.nextDueDate.year,
      r.nextDueDate.month,
      r.nextDueDate.day,
    );
    // Fuera de rango (vencimiento pasado la fecha de fin): jamás va a
    // registrarse → tampoco se recuerda (misma condición que `dueAsOf`).
    final end = r.endDate;
    if (end != null && due.isAfter(DateTime(end.year, end.month, end.day))) {
      continue;
    }
    final at = DateTime(due.year, due.month, due.day, reminderHour);
    if (!at.isAfter(now)) continue;
    // Un ingreso (nómina) no se "paga": el copy bifurca por tipo.
    final isIncome = r.type == TransactionType.income;
    out.add(
      PlannedReminder(
        key: 'rule:${r.id}',
        title: isIncome ? '¿Ya recibiste ${r.name}?' : '¿Ya pagaste ${r.name}?',
        body: isIncome
            ? 'Tienes este ingreso programado para hoy.'
            : 'Tienes este pago programado para hoy.',
        at: at,
      ),
    );
  }

  return out;
}
