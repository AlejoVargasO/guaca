import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/features/debts/domain/card_fee.dart';

/// Lógica pura del cobro de la cuota de manejo (sin BD ni reloj).
void main() {
  group('firstCuotaManejoCharge', () {
    test('arranca en el próximo ciclo, estrictamente futuro', () {
      // Hoy 10, día de cargo 15 → el 15 de este mes.
      expect(firstCuotaManejoCharge(DateTime(2026, 6, 10), 15),
          DateTime(2026, 6, 15));
      // Hoy ES el día de cargo → NO hoy (el saldo ya lo incluye), próximo mes.
      expect(firstCuotaManejoCharge(DateTime(2026, 6, 15), 15),
          DateTime(2026, 7, 15));
      // Hoy 20, día de cargo 15 → próximo mes.
      expect(firstCuotaManejoCharge(DateTime(2026, 6, 20), 15),
          DateTime(2026, 7, 15));
      // Día 31 en mes corto se topa a fin de mes.
      expect(firstCuotaManejoCharge(DateTime(2026, 1, 31), 31),
          DateTime(2026, 2, 28));
    });
  });

  group('dueCuotaManejoCharges', () {
    test('sin cobros si el próximo es futuro', () {
      final r = dueCuotaManejoCharges(
        nextCharge: DateTime(2026, 7, 15),
        chargeDay: 15,
        today: DateTime(2026, 6, 20),
      );
      expect(r.dueDates, isEmpty);
      expect(r.nextCharge, DateTime(2026, 7, 15));
    });

    test('un cobro cuando el próximo ya venció', () {
      final r = dueCuotaManejoCharges(
        nextCharge: DateTime(2026, 5, 15),
        chargeDay: 15,
        today: DateTime(2026, 6, 1),
      );
      expect(r.dueDates, [DateTime(2026, 5, 15)]);
      expect(r.nextCharge, DateTime(2026, 6, 15));
    });

    test('catch-up de varios meses, uno por mes', () {
      final r = dueCuotaManejoCharges(
        nextCharge: DateTime(2026, 3, 15),
        chargeDay: 15,
        today: DateTime(2026, 6, 1),
      );
      expect(r.dueDates, [
        DateTime(2026, 3, 15),
        DateTime(2026, 4, 15),
        DateTime(2026, 5, 15),
      ]);
      expect(r.nextCharge, DateTime(2026, 6, 15));
    });

    test('día 31 se topa a fin de mes en el catch-up', () {
      final r = dueCuotaManejoCharges(
        nextCharge: DateTime(2026, 1, 31),
        chargeDay: 31,
        today: DateTime(2026, 3, 1),
      );
      expect(r.dueDates, [DateTime(2026, 1, 31), DateTime(2026, 2, 28)]);
      expect(r.nextCharge, DateTime(2026, 3, 31));
    });
  });
}
