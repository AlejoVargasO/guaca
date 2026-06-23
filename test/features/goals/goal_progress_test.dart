import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/features/goals/domain/goal_progress.dart';

Goal _goal({required int target, DateTime? deadline}) => Goal(
      id: 1,
      name: 'Meta',
      targetAmount: target,
      deadline: deadline,
      archived: false,
      sortOrder: 0,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

void main() {
  group('monthsUntil', () {
    test('cuenta meses y nunca baja de 1', () {
      expect(monthsUntil(DateTime(2026, 6, 1), DateTime(2026, 12, 1)), 6);
      expect(monthsUntil(DateTime(2026, 6, 15), DateTime(2027, 6, 15)), 12);
      // Fecha pasada o el mismo mes → 1 (toca ya; no dividir por 0/negativo).
      expect(monthsUntil(DateTime(2026, 6, 1), DateTime(2026, 1, 1)), 1);
      expect(monthsUntil(DateTime(2026, 6, 20), DateTime(2026, 6, 5)), 1);
    });
  });

  group('goalHorizonMonths', () {
    test('usa 12 sin fecha; los meses hasta la fecha si la hay', () {
      expect(
          goalHorizonMonths(_goal(target: 1000000), DateTime(2026, 6, 1)), 12);
      expect(
          goalHorizonMonths(
              _goal(target: 1000000, deadline: DateTime(2026, 12, 1)),
              DateTime(2026, 6, 1)),
          6);
    });
  });

  group('GoalProgress', () {
    test('avance, faltante, logrado y aporte sugerido', () {
      final gp = GoalProgress(
        goal: _goal(target: 6000000),
        saved: 1500000,
        horizonMonths: 12,
      );
      expect(gp.target, 6000000);
      expect(gp.remaining, 4500000);
      expect(gp.progress, closeTo(0.25, 1e-9));
      expect(gp.achieved, isFalse);
      expect(gp.suggestedMonthly, 375000); // 4.5M / 12
      expect(gp.hasDeadline, isFalse);
    });

    test('logrado: progreso 1, faltante 0, sugerido 0', () {
      final gp = GoalProgress(
        goal: _goal(target: 2000000),
        saved: 2500000,
        horizonMonths: 6,
      );
      expect(gp.achieved, isTrue);
      expect(gp.remaining, 0);
      expect(gp.progress, 1.0);
      expect(gp.suggestedMonthly, 0);
    });

    test('con fecha cercana el aporte sugerido es mayor', () {
      final gp = GoalProgress(
        goal: _goal(target: 1200000, deadline: DateTime(2026, 9, 1)),
        saved: 0,
        horizonMonths: 3,
      );
      expect(gp.suggestedMonthly, 400000); // 1.2M / 3
      expect(gp.hasDeadline, isTrue);
    });
  });
}
