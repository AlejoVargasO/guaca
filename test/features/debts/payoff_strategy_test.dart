import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/finance/rate_conversion.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/debts/domain/min_payment_trap.dart';
import 'package:guaca/features/debts/domain/payoff_strategy.dart';

/// Préstamo de prueba con cuota fija (mínimos constantes → fácil de razonar).
PlanDebt _loan(String key, int balance, double rate, int installment) =>
    PlanDebt(
      key: key,
      name: key,
      balance: balance,
      monthlyRate: rate,
      minSpec: FixedInstallmentMin(installment),
    );

void main() {
  group('simulatePayoffStrategy — casos exactos', () {
    test(
        'tarjeta %-mínimo con piso 0: la cola de redondeo NO la vuelve eterna '
        '(pulido F2)', () {
      // 4% del saldo, piso $0, tasa mensual 2% (el % supera la tasa: la deuda
      // SÍ decrece). Con presupuesto fijo + rollover el plan debe terminar en
      // meses razonables y feasible=true — sin "no se acaba" cosmético.
      final card = PlanDebt(
        key: 'card',
        name: 'Visa',
        balance: 1000000,
        monthlyRate: 0.02,
        minSpec: const PercentOfBalanceMin(percent: 0.04, floor: 0),
      );
      final plan = simulatePayoffStrategy(
        debts: [card],
        strategy: PayoffStrategy.avalanche,
      );
      expect(plan.feasible, isTrue);
      expect(plan.totalMonths, lessThan(240)); // converge, no se arrastra
      expect(plan.perDebt.single.payoffMonth, isNotNull);
    });

    test('préstamo sin interés: capital / cuota meses, 0 intereses', () {
      final plan = simulatePayoffStrategy(
        debts: [_loan('a', 1200000, 0, 100000)],
        strategy: PayoffStrategy.snowball,
      );
      expect(plan.feasible, isTrue);
      expect(plan.totalMonths, 12);
      expect(plan.totalInterest, 0);
      expect(plan.totalPaid, 1200000);
      expect(plan.perDebt.single.payoffMonth, 12);
    });

    test('tasa patológica (acotada): no desborda ni da interés negativo (N40)', () {
      // Por el camino de producción la mensual viene de eaToMonthly, ya acotada.
      // Una deuda en fuga (mínimo % por debajo del interés) debe cortarse en el
      // techo anti-fuga: feasible=false y SIN un falso "se salda". Antes el int64
      // envolvía a negativo y la marcaba feasible=true con months pequeño.
      final rate = eaToMonthly(periodicToEa(1.0, RateFrequency.diaria));
      final fuga = PlanDebt(
        key: 'fuga',
        name: 'gota',
        balance: 1000000,
        monthlyRate: rate,
        minSpec: const PercentOfBalanceMin(percent: 0.05, floor: 10000),
      );
      final plan = simulatePayoffStrategy(
        debts: [fuga],
        strategy: PayoffStrategy.avalanche,
      );
      expect(plan.feasible, isFalse); // no es un falso "se salda"
      expect(plan.totalMonths, isNull);
      // El saldo crece (no envuelve a ≤0 por overflow): queda positivo al cortar.
      expect(plan.balanceByMonth.last, greaterThan(0));
    });

    test('pago fijo de \$150k sobre \$1M al 5% mensual → 9 meses', () {
      // Una sola deuda de interés-solo + extra equivale a un pago fijo
      // (mínimo = interés, y el extra completa el presupuesto constante).
      final plan = simulatePayoffStrategy(
        debts: [
          PlanDebt(
            key: 'gota',
            name: 'gota',
            balance: 1000000,
            monthlyRate: 0.05,
            minSpec: const InterestOnlyMin(),
          ),
        ],
        strategy: PayoffStrategy.avalanche,
        extraPerMonth: 100000, // mínimo = 50.000 → presupuesto 150.000
      );
      expect(plan.feasible, isTrue);
      expect(plan.totalMonths, 9);
    });
  });

  group('invariantes', () {
    test('interés total = pagado − capital inicial; meses = último pago', () {
      final debts = [
        _loan('a', 100000, 0.01, 20000),
        _loan('b', 2000000, 0.03, 60000),
      ];
      for (final s in PayoffStrategy.values) {
        final plan = simulatePayoffStrategy(
          debts: debts,
          strategy: s,
          extraPerMonth: 80000,
        );
        expect(plan.feasible, isTrue, reason: '$s');
        final initial = debts.fold<int>(0, (a, d) => a + d.balance);
        expect(plan.totalInterest, plan.totalPaid - initial, reason: '$s');
        final last = plan.perDebt
            .map((d) => d.payoffMonth ?? 0)
            .reduce((a, b) => a > b ? a : b);
        expect(plan.totalMonths, last, reason: '$s');
        // El interés por deuda nunca es negativo.
        for (final d in plan.perDebt) {
          expect(d.interestPaid, greaterThanOrEqualTo(0), reason: d.key);
        }
      }
    });
  });

  group('bola de nieve vs avalancha', () {
    final debts = [
      _loan('chica', 300000, 0.015, 40000), // saldo bajo, tasa baja
      _loan('grande', 1500000, 0.04, 60000), // saldo alto, tasa alta
    ];

    test(
      'cada estrategia adelanta su deuda objetivo (misma deuda, comparada)',
      () {
        final snow = simulatePayoffStrategy(
          debts: debts,
          strategy: PayoffStrategy.snowball,
          extraPerMonth: 120000,
        );
        final aval = simulatePayoffStrategy(
          debts: debts,
          strategy: PayoffStrategy.avalanche,
          extraPerMonth: 120000,
        );

        DebtPayoffResult byKey(StrategyPlan p, String k) =>
            p.perDebt.firstWhere((d) => d.key == k);

        // Bola de nieve ataca la pequeña: la salda antes que la avalancha.
        expect(
          byKey(snow, 'chica').payoffMonth!,
          lessThan(byKey(aval, 'chica').payoffMonth!),
        );
        // Avalancha ataca la de tasa alta: la salda antes que la bola de nieve.
        expect(
          byKey(aval, 'grande').payoffMonth!,
          lessThan(byKey(snow, 'grande').payoffMonth!),
        );
      },
    );

    test('la avalancha nunca paga más interés que la bola de nieve', () {
      final snow = simulatePayoffStrategy(
        debts: debts,
        strategy: PayoffStrategy.snowball,
        extraPerMonth: 120000,
      );
      final aval = simulatePayoffStrategy(
        debts: debts,
        strategy: PayoffStrategy.avalanche,
        extraPerMonth: 120000,
      );
      expect(aval.totalInterest, lessThanOrEqualTo(snow.totalInterest));
    });
  });

  group('casos límite', () {
    test('solo intereses sin extra → no se salda (la trampa)', () {
      final plan = simulatePayoffStrategy(
        debts: [
          PlanDebt(
            key: 'g',
            name: 'g',
            balance: 1000000,
            monthlyRate: 0.05,
            minSpec: const InterestOnlyMin(),
          ),
        ],
        strategy: PayoffStrategy.snowball,
      );
      expect(plan.feasible, isFalse);
      expect(plan.totalMonths, isNull);
      expect(plan.perDebt.single.payoffMonth, isNull);
    });

    test('fiado sin interés ni extra → no se salda; con extra sí', () {
      final fiado = PlanDebt(
        key: 'f',
        name: 'f',
        balance: 300000,
        monthlyRate: 0,
        minSpec: const NoMinimum(),
      );
      expect(
        simulatePayoffStrategy(
          debts: [fiado],
          strategy: PayoffStrategy.snowball,
        ).feasible,
        isFalse,
      );
      final conExtra = simulatePayoffStrategy(
        debts: [fiado],
        strategy: PayoffStrategy.snowball,
        extraPerMonth: 100000,
      );
      expect(conExtra.feasible, isTrue);
      expect(conExtra.totalMonths, 3); // 300.000 / 100.000, sin interés
      expect(conExtra.totalInterest, 0);
    });

    test('abono único acelera el plan', () {
      final debts = [_loan('a', 1000000, 0.02, 50000)];
      final sin = simulatePayoffStrategy(
        debts: debts,
        strategy: PayoffStrategy.snowball,
        extraPerMonth: 50000,
      );
      final con = simulatePayoffStrategy(
        debts: debts,
        strategy: PayoffStrategy.snowball,
        extraPerMonth: 50000,
        lumpSum: 400000,
      );
      expect(con.totalMonths!, lessThan(sin.totalMonths!));
      // El abono único reduce el interés total pagado.
      expect(con.totalInterest, lessThan(sin.totalInterest));
    });

    test('sin deudas → plan vacío y factible en 0 meses', () {
      final plan = simulatePayoffStrategy(
        debts: const [],
        strategy: PayoffStrategy.snowball,
      );
      expect(plan.feasible, isTrue);
      expect(plan.totalMonths, 0);
      expect(plan.totalInterest, 0);
      expect(plan.perDebt, isEmpty);
    });
  });

  group('guard anti-fuga (el mínimo no cubre el interés)', () {
    // Cuota fija de $100k sobre $10M al 4% mensual: el interés del primer mes
    // (400k) supera la cuota, el saldo CRECE. Antes desbordaba el int y daba un
    // falso "saldado en 710 meses" con intereses negativos.
    final runaway = _loan('fuga', 10000000, 0.04, 100000);

    test('no se da por saldada: feasible=false, sin meses, sin desborde', () {
      final plan = simulatePayoffStrategy(
        debts: [runaway],
        strategy: PayoffStrategy.avalanche,
      );
      expect(plan.feasible, isFalse);
      expect(plan.totalMonths, isNull);
      expect(plan.perDebt.single.payoffMonth, isNull);
      // El interés total nunca es negativo (no hubo desbordamiento del int).
      expect(plan.totalInterest, greaterThanOrEqualTo(0));
      expect(plan.totalPaid, greaterThanOrEqualTo(0));
    });

    test('extraNeededForMonths NO devuelve 0 para una deuda en fuga', () {
      const target = 800; // antes el desborde hacía achievable(0)=true → \$0
      final extra = extraNeededForMonths(
        debts: [runaway],
        strategy: PayoffStrategy.avalanche,
        targetMonths: target,
      );
      expect(extra, isNotNull);
      expect(extra!.pesos, greaterThan(0));
      final plan = simulatePayoffStrategy(
        debts: [runaway],
        strategy: PayoffStrategy.avalanche,
        extraPerMonth: extra.pesos,
      );
      expect(plan.feasible, isTrue);
      expect(plan.totalMonths!, lessThanOrEqualTo(target));
    });

    test('con suficiente extra, la deuda en fuga sí se salda', () {
      final plan = simulatePayoffStrategy(
        debts: [runaway],
        strategy: PayoffStrategy.avalanche,
        extraPerMonth: 1000000,
      );
      expect(plan.feasible, isTrue);
      expect(plan.totalInterest, greaterThan(0));
    });
  });

  group('balanceByMonth (curva de burndown)', () {
    test('empieza en el saldo, termina en 0 y no crece', () {
      final plan = simulatePayoffStrategy(
        debts: [_loan('a', 1200000, 0, 100000)],
        strategy: PayoffStrategy.snowball,
      );
      expect(plan.balanceByMonth.first, 1200000);
      expect(plan.balanceByMonth.last, 0);
      expect(plan.balanceByMonth.length, 13); // saldo inicial + 12 cierres
      expect(plan.balanceByMonth.length, plan.totalMonths! + 1);
      for (var i = 1; i < plan.balanceByMonth.length; i++) {
        expect(plan.balanceByMonth[i],
            lessThanOrEqualTo(plan.balanceByMonth[i - 1]));
      }
    });

    test('el abono único baja el saldo inicial de la serie', () {
      final plan = simulatePayoffStrategy(
        debts: [_loan('a', 1000000, 0.02, 50000)],
        strategy: PayoffStrategy.snowball,
        extraPerMonth: 50000,
        lumpSum: 300000,
      );
      expect(plan.balanceByMonth.first, 700000); // 1.000.000 - 300.000
    });
  });

  group('minimumOnlyBaseline', () {
    test('préstamos normales: suma intereses, sin "nunca paga"', () {
      final base = minimumOnlyBaseline([
        _loan('a', 1200000, 0, 100000),
        _loan('b', 600000, 0, 100000),
      ]);
      expect(base.anyNeverPays, isFalse);
      expect(base.totalMonths, 12); // el más largo
      expect(base.totalInterest, 0);
    });

    test('una deuda interés-solo marca anyNeverPays', () {
      final base = minimumOnlyBaseline([
        _loan('a', 1200000, 0, 100000),
        PlanDebt(
          key: 'g',
          name: 'g',
          balance: 500000,
          monthlyRate: 0.05,
          minSpec: const InterestOnlyMin(),
        ),
      ]);
      expect(base.anyNeverPays, isTrue);
      expect(base.totalMonths, isNull);
    });

    test(
      'H7: la base "solo mínimos" de una tarjeta % coincide con la trampa',
      () {
        // Misma tarjeta: 1.5M, 28% E.A., 4% del saldo con piso 50.000.
        const ea = 0.28;
        final trap = simulateMinimumPayment(
          balance: const Money(1500000),
          annualEffectiveRate: ea,
          rule: const MinimumPaymentRule(percent: 0.04, floor: Money(50000)),
        );
        final card = PlanDebt(
          key: 'c',
          name: 'Visa',
          balance: 1500000,
          monthlyRate: eaToMonthly(ea),
          minSpec: const PercentOfBalanceMin(percent: 0.04, floor: 50000),
        );
        final base = minimumOnlyBaseline([card]);

        // Antes el baseline subestimaba ~2× (fijaba el presupuesto en el mínimo
        // inicial). Ahora ambos motores dan EXACTAMENTE lo mismo.
        expect(base.anyNeverPays, isFalse);
        expect(base.totalMonths, trap.months);
        expect(base.totalInterest, trap.totalInterest.pesos);
      },
    );
  });

  group('extraNeededForMonths (what-if fecha → pago)', () {
    final debts = [
      _loan('a', 600000, 0.02, 30000),
      _loan('b', 900000, 0.035, 40000),
    ];

    test('el extra hallado logra el plazo, y uno peso menos no', () {
      const target = 10;
      final extra = extraNeededForMonths(
        debts: debts,
        strategy: PayoffStrategy.avalanche,
        targetMonths: target,
      );
      expect(extra, isNotNull);

      final conExtra = simulatePayoffStrategy(
        debts: debts,
        strategy: PayoffStrategy.avalanche,
        extraPerMonth: extra!.pesos,
      );
      expect(conExtra.feasible, isTrue);
      expect(conExtra.totalMonths!, lessThanOrEqualTo(target));

      if (extra.pesos > 0) {
        final menos = simulatePayoffStrategy(
          debts: debts,
          strategy: PayoffStrategy.avalanche,
          extraPerMonth: extra.pesos - 1,
        );
        // Con un peso menos, o tarda más o ni siquiera termina en el tope.
        expect(
          menos.totalMonths == null || menos.totalMonths! > target,
          isTrue,
        );
      }
    });

    test('si ya se logra sin extra, devuelve 0', () {
      final extra = extraNeededForMonths(
        debts: [_loan('x', 100000, 0, 100000)],
        strategy: PayoffStrategy.snowball,
        targetMonths: 5,
      );
      expect(extra, Money.zero);
    });

    test('plazo imposible (0 meses) → null', () {
      final extra = extraNeededForMonths(
        debts: debts,
        strategy: PayoffStrategy.snowball,
        targetMonths: 0,
      );
      expect(extra, isNull);
    });
  });
}
