import 'dart:developer' as developer;

import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/core/notifications/notification_service.dart';
import 'package:guaca/features/debts/data/credit_repository.dart';
import 'package:guaca/features/recurring/data/recurring_rule_repository.dart';
import 'package:guaca/features/recurring/domain/recurrence_schedule.dart';

/// Hora del día (local, America/Bogotá) a la que llegan los recordatorios.
const int _reminderHour = 9;

/// Programa los recordatorios por fecha: la **fecha límite de cada tarjeta**
/// (`Credit.paymentDueDay`) y las **recurrencias en modo recordatorio**
/// (`RecurringRule.nextDueDate`). Se invoca al abrir/retomar la app.
///
/// Reagenda desde cero (cancela todo y vuelve a programar) para que una regla o
/// tarjeta borrada/desactivada no deje un aviso huérfano. Las notificaciones
/// usan ids estables, así reagendar es idempotente. Solo agenda fechas futuras
/// (los vencimientos ya pasados los cubre la tarjeta "pendientes" del Inicio).
class PaymentReminderService {
  final CreditRepository _credits;
  final RecurringRuleRepository _rules;
  final NotificationService _notifications;

  PaymentReminderService(this._credits, this._rules, this._notifications);

  Future<void> refreshSchedule({required DateTime now}) async {
    // Solo los PENDIENTES (no borra avisos ya mostrados / sin leer).
    await _notifications.cancelAllPending();

    // Tarjetas de crédito con día límite de pago.
    final credits = await _credits.watchActiveCredits().first;
    for (final c in credits) {
      if (c.type != CreditType.creditCard || c.paymentDueDay == null) continue;
      final at = _nextReminderAt(c.paymentDueDay!, now);
      // Aislar cada agendado: un fallo (carrera de la hora, OEM) no debe tumbar
      // el resto de la programación de la sesión.
      try {
        await _notifications.scheduleReminder(
          id: _idFor('credit:${c.id}'),
          title: 'Pago de tu tarjeta ${c.name}',
          body:
              'Se acerca la fecha límite. Págala a tiempo para evitar intereses.',
          scheduledDate: at,
          payload: 'credit:${c.id}',
        );
      } catch (e, s) {
        developer.log('No se pudo agendar recordatorio de tarjeta ${c.id}',
            name: 'guaca', error: e, stackTrace: s);
      }
    }

    // Recurrencias en modo recordatorio (las de auto-registro no avisan: se
    // registran solas). Solo se agenda si su 9:00 a.m. aún es futura.
    final rules = await _rules.watchActiveRules().first;
    for (final r in rules) {
      if (r.autoRegister) continue;
      final at = DateTime(
          r.nextDueDate.year, r.nextDueDate.month, r.nextDueDate.day, _reminderHour);
      if (!at.isAfter(now)) continue;
      try {
        await _notifications.scheduleReminder(
          id: _idFor('rule:${r.id}'),
          title: '¿Ya pagaste ${r.name}?',
          body: 'Tienes este pago programado para hoy.',
          scheduledDate: at,
          payload: 'rule:${r.id}',
        );
      } catch (e, s) {
        developer.log('No se pudo agendar recordatorio de la regla ${r.id}',
            name: 'guaca', error: e, stackTrace: s);
      }
    }
  }

  /// Próxima fecha/hora (9:00 local) estrictamente futura en que cae el día
  /// límite [dayOfMonth] de una tarjeta. Si la de este mes ya pasó, salta al mes
  /// siguiente (con tope a fin de mes).
  DateTime _nextReminderAt(int dayOfMonth, DateTime now) {
    var due = nextDayOfMonthOnOrAfter(dayOfMonth, now);
    var at = DateTime(due.year, due.month, due.day, _reminderHour);
    if (!at.isAfter(now)) {
      due = nextDayOfMonthOnOrAfter(dayOfMonth, due.add(const Duration(days: 1)));
      at = DateTime(due.year, due.month, due.day, _reminderHour);
    }
    return at;
  }

  /// Id de notificación estable a partir de una clave de texto (cabe en int32).
  int _idFor(String key) => key.hashCode & 0x7fffffff;
}
