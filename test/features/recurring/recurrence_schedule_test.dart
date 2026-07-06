import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/tables/recurring_rules_table.dart';
import 'package:guaca/features/recurring/domain/recurrence_schedule.dart';

void main() {
  group('daysInMonth', () {
    test('febrero no bisiesto = 28, bisiesto = 29', () {
      expect(daysInMonth(2026, 2), 28);
      expect(daysInMonth(2024, 2), 29);
    });
    test('abril = 30, enero = 31', () {
      expect(daysInMonth(2026, 4), 30);
      expect(daysInMonth(2026, 1), 31);
    });
  });

  group('computeNextDueDate', () {
    test('semanal suma 7 días', () {
      expect(
        computeNextDueDate(
          frequency: RecurringFrequency.semanal,
          from: DateTime(2026, 6, 1),
        ),
        DateTime(2026, 6, 8),
      );
    });

    test('quincenal suma 14 días (cruza fin de mes)', () {
      expect(
        computeNextDueDate(
          frequency: RecurringFrequency.quincenal,
          from: DateTime(2026, 6, 25),
        ),
        DateTime(2026, 7, 9),
      );
    });

    test('mensual conserva el día del mes', () {
      expect(
        computeNextDueDate(
          frequency: RecurringFrequency.mensual,
          dayOfMonth: 15,
          from: DateTime(2026, 6, 15),
        ),
        DateTime(2026, 7, 15),
      );
    });

    test('mensual día 31 en febrero se topa a 28 (no desborda a marzo)', () {
      expect(
        computeNextDueDate(
          frequency: RecurringFrequency.mensual,
          dayOfMonth: 31,
          from: DateTime(2026, 1, 31),
        ),
        DateTime(2026, 2, 28),
      );
    });

    test('mensual día 31 en febrero bisiesto se topa a 29', () {
      expect(
        computeNextDueDate(
          frequency: RecurringFrequency.mensual,
          dayOfMonth: 31,
          from: DateTime(2024, 1, 31),
        ),
        DateTime(2024, 2, 29),
      );
    });

    test('mensual de diciembre pasa a enero del año siguiente', () {
      expect(
        computeNextDueDate(
          frequency: RecurringFrequency.mensual,
          dayOfMonth: 10,
          from: DateTime(2026, 12, 10),
        ),
        DateTime(2027, 1, 10),
      );
    });

    test('mensual sin dayOfMonth usa el día de la fecha base', () {
      expect(
        computeNextDueDate(
          frequency: RecurringFrequency.mensual,
          from: DateTime(2026, 6, 20),
        ),
        DateTime(2026, 7, 20),
      );
    });

    test('anual suma un año, con tope de fin de mes (29-feb → 28-feb)', () {
      expect(
        computeNextDueDate(
          frequency: RecurringFrequency.anual,
          from: DateTime(2024, 2, 29),
        ),
        DateTime(2025, 2, 28),
      );
      expect(
        computeNextDueDate(
          frequency: RecurringFrequency.anual,
          from: DateTime(2026, 3, 15),
        ),
        DateTime(2027, 3, 15),
      );
    });
  });

  group('advancePastDate', () {
    test('salta los vencimientos perdidos hasta el primer futuro', () {
      // Mensual día 1 desde el 1-ene; con la app cerrada hasta el 10-mar, el
      // próximo vencimiento futuro es el 1-abr (no se generan los intermedios).
      expect(
        advancePastDate(
          frequency: RecurringFrequency.mensual,
          dayOfMonth: 1,
          from: DateTime(2026, 1, 1),
          after: DateTime(2026, 3, 10),
        ),
        DateTime(2026, 4, 1),
      );
    });

    test('un solo paso cuando el siguiente ya es futuro', () {
      expect(
        advancePastDate(
          frequency: RecurringFrequency.mensual,
          dayOfMonth: 15,
          from: DateTime(2026, 6, 15),
          after: DateTime(2026, 6, 15),
        ),
        DateTime(2026, 7, 15),
      );
    });
  });

  group('nextDayOfMonthOnOrAfter', () {
    test('mismo mes si el día aún no pasó', () {
      expect(
        nextDayOfMonthOnOrAfter(15, DateTime(2026, 6, 10)),
        DateTime(2026, 6, 15),
      );
    });
    test('el día de hoy cuenta (on-or-after)', () {
      expect(
        nextDayOfMonthOnOrAfter(15, DateTime(2026, 6, 15)),
        DateTime(2026, 6, 15),
      );
    });
    test('mes siguiente si el día ya pasó', () {
      expect(
        nextDayOfMonthOnOrAfter(5, DateTime(2026, 6, 20)),
        DateTime(2026, 7, 5),
      );
    });
    test('día 31 se topa al último día del mes corto', () {
      expect(
        nextDayOfMonthOnOrAfter(31, DateTime(2026, 2, 5)),
        DateTime(2026, 2, 28),
      );
    });
  });
}
