import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/finance/amortization.dart';
import 'package:guaca/core/money/money.dart';

void main() {
  group('Amortización sistema francés (P=1.000.000, 24% E.A., 12 cuotas)', () {
    final plan = buildFrenchPlan(
      principal: const Money(1000000),
      annualEffectiveRate: 0.24,
      installments: 12,
    );

    test('cuota fija, intereses totales y total pagado', () {
      expect(plan.installment, const Money(93453));
      expect(plan.totalInterest, const Money(121431));
      expect(plan.totalPaid, const Money(1121431));
    });

    test('primer mes: interés y saldo', () {
      expect(plan.schedule.first.interest, const Money(18088));
      expect(plan.schedule.first.balance, const Money(924635));
    });

    test('última cuota absorbe el residuo y deja saldo exactamente 0', () {
      expect(plan.schedule.last.payment, const Money(93448));
      expect(plan.schedule.last.balance, Money.zero);
    });

    test('invariante: P + intereses == total pagado', () {
      expect(plan.totalPaid.pesos, 1000000 + plan.totalInterest.pesos);
    });
  });

  test('sin interés (préstamo familiar) reparte en cuotas iguales', () {
    final plan = buildFrenchPlan(
      principal: const Money(1200000),
      annualEffectiveRate: 0.0,
      installments: 12,
    );
    expect(plan.installment, const Money(100000));
    expect(plan.totalInterest, Money.zero);
    expect(plan.schedule.last.balance, Money.zero);
  });
}
