import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/informal_debts_table.dart';
import 'package:guaca/features/debts/data/informal_debt_repository.dart';

void main() {
  late AppDatabase db;
  late InformalDebtRepository repo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = InformalDebtRepository(db);
  });
  tearDown(() => db.close());

  Future<int> balanceOf(int debtId) async {
    final entries = await repo.watchAllEntries().first;
    return entries
        .where((e) => e.debtId == debtId)
        .fold<int>(0, (s, e) => s + e.amount);
  }

  test('createDebt crea la deuda con su movimiento inicial (saldo derivado)',
      () async {
    final id = await repo.createDebt(
      type: InformalDebtType.iOweThem,
      personName: 'Doña Marta',
      initialAmount: 100000,
      hasInterest: true,
      interestRate: 0.20,
      interestFrequency: InterestFrequency.monthly,
    );
    final debts = await repo.watchActiveDebts().first;
    expect(debts.length, 1);
    expect(debts.first.personName, 'Doña Marta');
    expect(debts.first.hasInterest, isTrue);
    expect(await balanceOf(id), 100000);
  });

  test('saldo corrido: aumentar suma, abonar resta', () async {
    final id = await repo.createDebt(
      type: InformalDebtType.theyOweMe,
      personName: 'Primo',
      initialAmount: 50000,
    );
    await repo.addEntry(debtId: id, amount: 30000); // le fié 30k más
    await repo.addEntry(debtId: id, amount: -40000); // me abonó 40k
    expect(await balanceOf(id), 40000); // 50 + 30 − 40
  });

  test('deleteDebt borra la deuda y sus movimientos (cascade)', () async {
    final id = await repo.createDebt(
      type: InformalDebtType.theyOweMe,
      personName: 'Vecino',
      initialAmount: 20000,
    );
    await repo.deleteDebt(id);
    expect(await repo.watchActiveDebts().first, isEmpty);
    expect(await repo.watchAllEntries().first, isEmpty);
  });
}
