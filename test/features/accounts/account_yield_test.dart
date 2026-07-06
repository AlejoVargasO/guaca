import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/features/accounts/domain/account_yield.dart';

Account _account(int id, int balance, {double? ea, AccountType? type}) =>
    Account(
      id: id,
      name: 'Cuenta $id',
      type: type ?? AccountType.ahorro,
      institutionCode: null,
      balance: balance,
      archived: false,
      gmfExempt: false,
      interestRateEa: ea,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

void main() {
  group('projectedMonthlyYield', () {
    test('13% E.A. sobre \$1.000.000 rinde ~\$10.237/mes (tasa compuesta)', () {
      // 1,13^(1/12) − 1 = 1,0237% mensual — NO 13/12 = 1,083% (interés
      // simple): la proyección usa la mensual EQUIVALENTE, como el resto de
      // la app (eaToMonthly).
      expect(projectedMonthlyYield(balance: 1000000, ea: 0.13), 10237);
    });

    test('saldo cero, negativo o tasa cero → 0 (sin proyección fantasma)', () {
      expect(projectedMonthlyYield(balance: 0, ea: 0.13), 0);
      expect(projectedMonthlyYield(balance: -50000, ea: 0.13), 0);
      expect(projectedMonthlyYield(balance: 1000000, ea: 0), 0);
    });
  });

  group('totalProjectedMonthlyYield', () {
    test('suma solo las cuentas con tasa capturada', () {
      final accounts = [
        _account(1, 1000000, ea: 0.13), // ~10.237
        _account(2, 2000000), // sin tasa: no rinde
        _account(3, 500000, ea: 0.10, type: AccountType.cdt), // ~3.987
      ];
      expect(
        totalProjectedMonthlyYield(accounts),
        projectedMonthlyYield(balance: 1000000, ea: 0.13) +
            projectedMonthlyYield(balance: 500000, ea: 0.10),
      );
    });

    test('sin cuentas que rindan → 0', () {
      expect(totalProjectedMonthlyYield([_account(1, 1000000)]), 0);
    });
  });
}
