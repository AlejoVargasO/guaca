import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/features/debts/data/credit_repository.dart';

void main() {
  late AppDatabase db;
  late CreditRepository repo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = CreditRepository(db);
  });
  tearDown(() => db.close());

  test('createCard y watchActiveCredits', () async {
    await repo.createCard(
      name: 'Visa',
      currentBalance: 1500000,
      tasaEa: 0.28,
      minPaymentType: MinPaymentType.percentOfBalance,
      minPaymentValue: 0.04,
    );
    final credits = await repo.watchActiveCredits().first;
    expect(credits.length, 1);
    expect(credits.first.type, CreditType.creditCard);
    expect(credits.first.currentBalance, 1500000);
  });

  test('createLoan guarda principal y plazo', () async {
    await repo.createLoan(
      name: 'Crédito carro',
      principal: 1000000,
      tasaEa: 0.24,
      termMonths: 12,
    );
    final loan = (await repo.watchActiveCredits().first).first;
    expect(loan.type, CreditType.loan);
    expect(loan.currentBalance, 1000000);
    expect(loan.principalOriginal, 1000000);
    expect(loan.termMonths, 12);
  });

  test('registerPayment baja el saldo de forma atómica', () async {
    final id = await repo.createLoan(
      name: 'Préstamo',
      principal: 1000000,
      tasaEa: 0.24,
      termMonths: 12,
    );
    await repo.registerPayment(id, 300000);
    expect((await repo.watchActiveCredits().first).first.currentBalance, 700000);
  });

  test('pagar todo el saldo marca el crédito como saldado (sale de activos)',
      () async {
    final id = await repo.createCard(
      name: 'Visa',
      currentBalance: 200000,
      tasaEa: 0.28,
      minPaymentType: MinPaymentType.fixedAmount,
      minPaymentValue: 50000,
    );
    await repo.registerPayment(id, 200000);
    expect(await repo.watchActiveCredits().first, isEmpty);
    final settled = await (db.select(db.credits)..where((c) => c.id.equals(id)))
        .getSingle();
    expect(settled.isPaid, isTrue);
    expect(settled.currentBalance, 0);
  });
}
