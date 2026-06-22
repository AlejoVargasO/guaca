import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/budgets/domain/budget_status.dart';

BudgetStatus _status(int limit, int spent) => BudgetStatus(
      categoryId: 1,
      categoryName: 'Mercado',
      categoryIcon: 'mercado',
      categoryColor: 0xFF000000,
      categoryArchived: false,
      limit: Money(limit),
      spent: Money(spent),
    );

void main() {
  group('BudgetStatus semáforo (umbrales 60% / 85%)', () {
    test('ok por debajo del 60%', () {
      expect(_status(100000, 0).level, BudgetLevel.ok);
      expect(_status(100000, 59999).level, BudgetLevel.ok);
    });

    test('warning entre 60% y 85%', () {
      expect(_status(100000, 60000).level, BudgetLevel.warning);
      expect(_status(100000, 84999).level, BudgetLevel.warning);
    });

    test('danger entre 85% y el límite (incluido)', () {
      expect(_status(100000, 85000).level, BudgetLevel.danger);
      expect(_status(100000, 100000).level, BudgetLevel.danger);
    });

    test('over por encima del límite', () {
      expect(_status(100000, 100001).level, BudgetLevel.over);
      expect(_status(100000, 250000).level, BudgetLevel.over);
    });
  });

  group('BudgetStatus cálculos', () {
    test('remaining y overspent', () {
      expect(_status(100000, 30000).remaining, const Money(70000));
      expect(_status(100000, 120000).remaining, const Money(-20000));
      expect(_status(100000, 120000).overspent, const Money(20000));
      expect(_status(100000, 120000).isOverBudget, isTrue);
      expect(_status(100000, 80000).isOverBudget, isFalse);
    });

    test('progress se satura en 1 (el sobregiro se comunica aparte)', () {
      expect(_status(100000, 50000).progress, 0.5);
      expect(_status(100000, 200000).progress, 1.0);
    });
  });
}
