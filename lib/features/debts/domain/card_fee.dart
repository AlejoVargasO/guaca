import 'package:guaca/core/database/tables/recurring_rules_table.dart';
import 'package:guaca/features/recurring/domain/recurrence_schedule.dart';

/// Día del mes en que se cobra la cuota de manejo: el día de **corte** de la
/// tarjeta (cuando el banco la factura) o el 1 si no hay corte configurado.
int cuotaManejoChargeDay(int? cutDay) => cutDay ?? 1;

/// Primer cobro de cuota de manejo: la próxima vez que caiga [chargeDay]
/// **estrictamente después** de [now]. Arranca en el PRÓXIMO ciclo a propósito:
/// el saldo que el usuario ingresó al crear la tarjeta ya suele incluir la cuota
/// del ciclo actual, así que no la recobramos. Función pura.
DateTime firstCuotaManejoCharge(DateTime now, int chargeDay) {
  final tomorrow = DateTime(
    now.year,
    now.month,
    now.day,
  ).add(const Duration(days: 1));
  return nextDayOfMonthOnOrAfter(chargeDay, tomorrow);
}

/// Cobros de cuota de manejo pendientes (fecha `<= today`) a partir del próximo
/// cobro agendado [nextCharge], más el nuevo próximo cobro futuro. Hace
/// **catch-up** mensual: si la app no se abrió en varios meses, devuelve un cobro
/// por cada mes perdido (cada uno fechado en su propio vencimiento). Función pura
/// (reusa el calendario mensual de las recurrencias, con tope de seguridad).
({List<DateTime> dueDates, DateTime nextCharge}) dueCuotaManejoCharges({
  required DateTime nextCharge,
  required int chargeDay,
  required DateTime today,
}) {
  final cutoff = DateTime(today.year, today.month, today.day);
  var next = DateTime(nextCharge.year, nextCharge.month, nextCharge.day);
  final due = <DateTime>[];
  var guard = 0;
  while (!next.isAfter(cutoff) && guard < 600) {
    due.add(next);
    next = computeNextDueDate(
      frequency: RecurringFrequency.mensual,
      dayOfMonth: chargeDay,
      from: next,
    );
    guard++;
  }
  return (dueDates: due, nextCharge: next);
}
