import 'dart:developer' as developer;

import 'package:guaca/core/notifications/notification_service.dart';
import 'package:guaca/features/debts/data/credit_repository.dart';
import 'package:guaca/features/recurring/data/recurring_rule_repository.dart';
import 'package:guaca/features/recurring/domain/reminder_plan.dart';

/// Programa los recordatorios por fecha: por cada tarjeta su **fecha límite**
/// (`Credit.paymentDueDay`) y su **corte** (`Credit.cutDay`), y las
/// **recurrencias en modo recordatorio** (`RecurringRule.nextDueDate`). Se invoca
/// al abrir/retomar la app.
///
/// La decisión de qué agendar vive en [planReminders] (pura); aquí solo cancelamos
/// lo pendiente y mandamos cada aviso al plugin. Reagenda desde cero para que una
/// regla/tarjeta borrada o desactivada no deje un aviso huérfano; los ids son
/// estables, así reagendar es idempotente. Solo agenda fechas futuras (los
/// vencimientos pasados los cubre la tarjeta "pendientes" del Inicio).
class PaymentReminderService {
  final CreditRepository _credits;
  final RecurringRuleRepository _rules;
  final NotificationService _notifications;

  PaymentReminderService(this._credits, this._rules, this._notifications);

  Future<void> refreshSchedule({required DateTime now}) async {
    final credits = await _credits.watchActiveCredits().first;
    final rules = await _rules.watchActiveRules().first;
    final planned = planReminders(credits: credits, rules: rules, now: now);

    // Solo los PENDIENTES (no borra avisos ya mostrados / sin leer).
    await _notifications.cancelAllPending();

    for (final p in planned) {
      // Aislar cada agendado: un fallo (carrera de la hora, OEM) no debe tumbar
      // el resto de la programación de la sesión.
      try {
        await _notifications.scheduleReminder(
          id: _idFor(p.key),
          title: p.title,
          body: p.body,
          scheduledDate: p.at,
          payload: p.payload,
        );
      } catch (e, s) {
        developer.log(
          'No se pudo agendar el recordatorio ${p.key}',
          name: 'guaca',
          error: e,
          stackTrace: s,
        );
      }
    }
  }

  /// Id de notificación estable a partir de una clave de texto. Vive en la
  /// MITAD BAJA del espacio int32 (bit 30 apagado); los avisos de presupuesto/
  /// gustos usan la mitad alta — así un recordatorio jamás pisa una alerta por
  /// colisión de hash (diferido del review S1). Cambiar el esquema es seguro:
  /// refreshSchedule reagenda desde cero con cancelAllPending.
  int _idFor(String key) => key.hashCode & 0x3fffffff;
}
