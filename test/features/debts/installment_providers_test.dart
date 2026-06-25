import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';
import 'package:guaca/features/debts/data/informal_debt_view.dart';
import 'package:guaca/features/debts/domain/credit_utilization.dart';
import 'package:guaca/features/debts/domain/payoff_strategy.dart';
import 'package:guaca/features/debts/presentation/debt_format.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';

InstallmentPurchase _plan({
  int id = 7,
  int creditId = 1,
  required int principal,
  required int installments,
  int installmentsPaid = 0,
  double tasaEa = 0,
  bool isSettled = false,
}) =>
    InstallmentPurchase(
      id: id,
      creditId: creditId,
      description: 'Nevera',
      principal: principal,
      installments: installments,
      installmentsPaid: installmentsPaid,
      tasaEa: tasaEa,
      purchaseDate: DateTime(2026, 6, 10),
      isSettled: isSettled,
      createdAt: DateTime(2026, 6, 10),
      updatedAt: DateTime(2026, 6, 10),
    );

Credit _card({int id = 1, required int balance, int? limit}) => Credit(
      id: id,
      type: CreditType.creditCard,
      name: 'Visa',
      currentBalance: balance,
      tasaEa: 0.28,
      creditLimit: limit,
      isPaid: false,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

Account _account(int balance) => Account(
      id: 1,
      name: 'Banco',
      type: AccountType.cuentaBancaria,
      institutionCode: null,
      balance: balance,
      archived: false,
      gmfExempt: false,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

void main() {
  group('planDebtFromInstallment (puro)', () {
    test('mapea pendiente, próxima cuota y nombre', () {
      final d = planDebtFromInstallment(
          _plan(principal: 1200000, installments: 12, installmentsPaid: 3),
          cardName: 'Visa');
      expect(d.key, 'installment:7');
      expect(d.name, 'Visa · Nevera');
      expect(d.balance, 900000); // pendiente tras 3 cuotas
      expect(d.monthlyRate, 0); // MSI
      expect(d.minSpec, isA<FixedInstallmentMin>());
      expect((d.minSpec as FixedInstallmentMin).installment, 100000); // cuota
    });

    test('sin cardName usa solo la descripción', () {
      final d =
          planDebtFromInstallment(_plan(principal: 1200000, installments: 12));
      expect(d.name, 'Nevera');
    });
  });

  group('cupo con pendiente de cuotas', () {
    test('availableCupo descuenta el pendiente de los planes', () {
      final c = _card(balance: 200000, limit: 3000000);
      // Cupo = 3.000.000 − 200.000 rotativo − 1.200.000 en cuotas = 1.600.000.
      expect(availableCupo(c, installmentDebt: 1200000), 1600000);
      // Sin planes, igual que antes.
      expect(availableCupo(c), 2800000);
    });

    test('cupoUtilization usa rotativo + pendiente', () {
      final c = _card(balance: 300000, limit: 3000000);
      // (300.000 + 1.200.000) / 3.000.000 = 0,5.
      expect(cupoUtilization(c, installmentDebt: 1200000), closeTo(0.5, 1e-9));
    });
  });

  group('totalBalanceOf ("Tu dinero")', () {
    test('resta el rotativo de la tarjeta Y el pendiente de las cuotas', () {
      final money = totalBalanceOf(
        [_account(2000000)],
        [_card(balance: 100000)], // rotativo
        [_plan(principal: 1200000, installments: 12)], // pendiente 1.200.000
      );
      // 2.000.000 − 100.000 − 1.200.000 = 700.000.
      expect(money, const Money(700000));
    });

    test('a medida que se pagan cuotas, el pendiente baja y "Tu dinero" sube', () {
      final money = totalBalanceOf(
        [_account(2000000)],
        [_card(balance: 0)],
        [_plan(principal: 1200000, installments: 12, installmentsPaid: 3)],
      );
      // Pendiente tras 3 cuotas = 900.000 → 2.000.000 − 900.000 = 1.100.000.
      expect(money, const Money(1100000));
    });

    test('un plan saldado no resta (se filtra antes con isSettled)', () {
      // El provider pasa solo planes activos; un plan completo tiene pendiente 0
      // de todos modos.
      final money = totalBalanceOf(
        [_account(2000000)],
        const <Credit>[],
        [
          _plan(
              principal: 1200000,
              installments: 12,
              installmentsPaid: 12,
              isSettled: true)
        ],
      );
      expect(money, const Money(2000000));
    });
  });

  group('buildPlanDebts (descomposición)', () {
    test('descompone la tarjeta en rotativo + un plan por compra', () {
      final debts = buildPlanDebts(
        credits: [_card(id: 1, balance: 100000)],
        plans: [_plan(creditId: 1, principal: 1200000, installments: 12)],
        informal: const <InformalDebtView>[],
      );
      expect(debts.length, 2);
      final rotativo = debts.firstWhere((d) => d.key == 'credit:1');
      final plan = debts.firstWhere((d) => d.key.startsWith('installment:'));
      expect(rotativo.balance, 100000);
      expect(plan.balance, 1200000);
      expect(plan.name, 'Visa · Nevera');
      // El total adeudado (Dashboard) cuadra con "Tu dinero": rotativo + pendiente.
      expect(debts.fold<int>(0, (a, d) => a + d.balance), 1300000);
    });

    test('una tarjeta sin saldo rotativo aporta solo sus planes', () {
      final debts = buildPlanDebts(
        credits: [_card(id: 1, balance: 0)],
        plans: [_plan(creditId: 1, principal: 1200000, installments: 12)],
        informal: const <InformalDebtView>[],
      );
      expect(debts.length, 1); // sin rotativo (saldo 0)
      expect(debts.single.key, startsWith('installment:'));
    });

    test('un plan completo no entra', () {
      final debts = buildPlanDebts(
        credits: const <Credit>[],
        plans: [
          _plan(principal: 1200000, installments: 12, installmentsPaid: 12)
        ],
        informal: const <InformalDebtView>[],
      );
      expect(debts, isEmpty);
    });
  });
}
