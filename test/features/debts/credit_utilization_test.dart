import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/features/debts/domain/credit_utilization.dart';

Credit _card({int? limit, required int balance}) => Credit(
      id: 1,
      type: CreditType.creditCard,
      name: 'Visa',
      currentBalance: balance,
      tasaEa: 0.28,
      creditLimit: limit,
      isPaid: false,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

void main() {
  group('cupoLevelFor', () {
    test('umbrales 30/50: <30 bajo, 30–50 medio, >50 alto', () {
      expect(cupoLevelFor(0.0), CupoLevel.low);
      expect(cupoLevelFor(0.29), CupoLevel.low);
      expect(cupoLevelFor(0.30), CupoLevel.medium);
      expect(cupoLevelFor(0.50), CupoLevel.medium);
      expect(cupoLevelFor(0.51), CupoLevel.high);
      expect(cupoLevelFor(1.2), CupoLevel.high); // sobrecupo
    });
  });

  group('availableCupo', () {
    test('cupo − saldo; null sin cupo; negativo en sobrecupo', () {
      expect(availableCupo(_card(limit: 1000000, balance: 300000)), 700000);
      expect(availableCupo(_card(balance: 300000)), isNull);
      expect(availableCupo(_card(limit: 1000000, balance: 1200000)), -200000);
    });
  });

  group('cupoUtilization', () {
    test('saldo / cupo; null sin cupo o cupo 0', () {
      expect(cupoUtilization(_card(limit: 1000000, balance: 300000)), 0.3);
      expect(cupoUtilization(_card(limit: 0, balance: 300000)), isNull);
      expect(cupoUtilization(_card(balance: 300000)), isNull);
    });
  });
}
