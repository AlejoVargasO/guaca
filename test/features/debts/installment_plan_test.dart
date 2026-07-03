import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/debts/domain/installment_plan.dart';

InstallmentPurchase _plan({
  required int principal,
  required int installments,
  int installmentsPaid = 0,
  double tasaEa = 0,
  DateTime? purchaseDate,
}) =>
    InstallmentPurchase(
      id: 1,
      creditId: 1,
      description: 'Nevera',
      principal: principal,
      installments: installments,
      installmentsPaid: installmentsPaid,
      tasaEa: tasaEa,
      purchaseDate: purchaseDate ?? DateTime(2026, 6, 10),
      isSettled: false,
      createdAt: DateTime(2026, 6, 10),
      updatedAt: DateTime(2026, 6, 10),
    );

void main() {
  group('MSI (Nevera \$1.200.000 / 12 sin interés)', () {
    test('la cuota reparte el principal en N (sin interés)', () {
      expect(installmentAmount(_plan(principal: 1200000, installments: 12)),
          const Money(100000));
    });

    test('pendiente: principal al inicio, baja con cada cuota, 0 al final', () {
      expect(remainingBalance(_plan(principal: 1200000, installments: 12)),
          const Money(1200000));
      expect(
          remainingBalance(_plan(
              principal: 1200000, installments: 12, installmentsPaid: 3)),
          const Money(900000));
      expect(
          remainingBalance(_plan(
              principal: 1200000, installments: 12, installmentsPaid: 12)),
          Money.zero);
    });

    test('próxima cuota es 100.000 hasta la última y 0 al completar', () {
      expect(
          nextInstallmentAmount(_plan(principal: 1200000, installments: 12)),
          const Money(100000));
      expect(
          nextInstallmentAmount(_plan(
              principal: 1200000, installments: 12, installmentsPaid: 11)),
          const Money(100000)); // última cuota (residuo 0 porque 1.2M/12 es exacto)
      expect(
          nextInstallmentAmount(_plan(
              principal: 1200000, installments: 12, installmentsPaid: 12)),
          Money.zero);
    });

    test('cuotas restantes y completado', () {
      final p =
          _plan(principal: 1200000, installments: 12, installmentsPaid: 5);
      expect(installmentsRemaining(p), 7);
      expect(isInstallmentComplete(p), isFalse);
      expect(
          isInstallmentComplete(_plan(
              principal: 1200000, installments: 12, installmentsPaid: 12)),
          isTrue);
    });
  });

  group('MSI con residuo (\$1.000.000 / 3)', () {
    // 1.000.000 / 3 = 333.333,33 → cuota nominal 333.333; la última absorbe el
    // residuo para que el saldo cierre EXACTAMENTE en 0.
    test('cuota nominal redondeada', () {
      expect(installmentAmount(_plan(principal: 1000000, installments: 3)),
          const Money(333333));
    });

    test('la última cuota absorbe el residuo (Σ cuotas = principal)', () {
      final base = _plan(principal: 1000000, installments: 3);
      final c1 = nextInstallmentAmount(base).pesos; // 333.333
      final c2 = nextInstallmentAmount(_plan(
              principal: 1000000, installments: 3, installmentsPaid: 1))
          .pesos;
      final c3 = nextInstallmentAmount(_plan(
              principal: 1000000, installments: 3, installmentsPaid: 2))
          .pesos; // absorbe el residuo
      expect(c1 + c2 + c3, 1000000);
      // El pendiente llega a 0 exacto tras las 3.
      expect(
          remainingBalance(_plan(
              principal: 1000000, installments: 3, installmentsPaid: 3)),
          Money.zero);
    });
  });

  group('Compra diferida CON interés (\$1.000.000 / 12 a 24% E.A.)', () {
    final p = _plan(principal: 1000000, installments: 12, tasaEa: 0.24);

    test('la cuota es la francesa (mayor que principal/N)', () {
      // Mismo escenario que amortization_test: cuota 93.453 (> 83.333 de MSI).
      expect(installmentAmount(p), const Money(93453));
    });

    test('Σ capital pagado = principal (el interés es costo aparte)', () {
      // El pendiente baja por el CAPITAL de cada cuota; al completar, 0.
      expect(
          remainingBalance(_plan(
              principal: 1000000,
              installments: 12,
              tasaEa: 0.24,
              installmentsPaid: 12)),
          Money.zero);
      // Tras 1 cuota, el pendiente bajó solo el capital (cuota − interés del mes),
      // no la cuota entera → sigue por encima de principal − cuota.
      final tras1 = remainingBalance(_plan(
          principal: 1000000,
          installments: 12,
          tasaEa: 0.24,
          installmentsPaid: 1));
      expect(tras1, const Money(924635)); // = principal − capital del mes 1
      expect(tras1.pesos, greaterThan(1000000 - 93453));
    });
  });

  group('nextDueDate', () {
    test('la próxima cuota avanza un mes por cada cuota pagada', () {
      final base = _plan(
          principal: 1200000,
          installments: 12,
          purchaseDate: DateTime(2026, 6, 10));
      expect(nextDueDate(base), DateTime(2026, 7, 10)); // primera cuota
      expect(
          nextDueDate(_plan(
              principal: 1200000,
              installments: 12,
              installmentsPaid: 2,
              purchaseDate: DateTime(2026, 6, 10))),
          DateTime(2026, 9, 10));
    });

    test('el día se topa al fin de mes (no desborda al mes siguiente)', () {
      // Compra el 31-ene: la cuota de febrero vence a FIN de febrero, no el
      // 3 de marzo (DateTime(2026, 2, 31) desborda en Dart — CONCERNS.md).
      final eneroTreintaYUno = _plan(
          principal: 1200000,
          installments: 12,
          purchaseDate: DateTime(2026, 1, 31));
      expect(nextDueDate(eneroTreintaYUno), DateTime(2026, 2, 28));
      // La cuota de marzo (mes de 31) vuelve al día 31 (sin corrimiento).
      expect(
          nextDueDate(_plan(
              principal: 1200000,
              installments: 12,
              installmentsPaid: 1,
              purchaseDate: DateTime(2026, 1, 31))),
          DateTime(2026, 3, 31));
      // Abril (30 días) topa al 30.
      expect(
          nextDueDate(_plan(
              principal: 1200000,
              installments: 12,
              installmentsPaid: 2,
              purchaseDate: DateTime(2026, 1, 31))),
          DateTime(2026, 4, 30));
      // Año bisiesto: compra 31-dic-2027 → cuota de feb-2028 el 29.
      expect(
          nextDueDate(_plan(
              principal: 1200000,
              installments: 12,
              installmentsPaid: 1,
              purchaseDate: DateTime(2027, 12, 31))),
          DateTime(2028, 2, 29));
    });
  });
}
