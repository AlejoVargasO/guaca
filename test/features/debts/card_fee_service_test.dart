import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/default_categories.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/debts/data/card_fee_service.dart';
import 'package:guaca/features/debts/data/credit_repository.dart';
import 'package:guaca/features/debts/presentation/debt_format.dart';
import 'package:guaca/features/transactions/data/transaction_repository.dart';

/// El barrido que cobra la cuota de manejo, contra una BD en memoria (que siembra
/// las categorías por defecto, incluida "Comisiones y cargos").
void main() {
  late AppDatabase db;
  late CreditRepository credits;
  late CardFeeService service;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    credits = CreditRepository(db);
    service = CardFeeService(credits, TransactionRepository(db), db);
  });
  tearDown(() => db.close());

  Future<int> makeCard({int? cuotaManejo, int cutDay = 15}) {
    return credits.createCard(
      name: 'Visa',
      currentBalance: 800000,
      tasaEa: 0.2879,
      cutDay: cutDay,
      minPaymentType: MinPaymentType.percentOfBalance,
      minPaymentValue: 0.04,
      cuotaManejo: cuotaManejo,
    );
  }

  Future<int> balanceOf(int id) async =>
      (await (db.select(db.credits)..where((c) => c.id.equals(id))).getSingle())
          .currentBalance;

  Future<int?> nextChargeMonth(int id) async {
    final c =
        await (db.select(db.credits)..where((x) => x.id.equals(id))).getSingle();
    return c.cuotaManejoNextCharge?.month;
  }

  test('cobra la cuota: crea un gasto en la tarjeta, sube la deuda y avanza',
      () async {
    final id = await makeCard(cuotaManejo: 35000, cutDay: 15);
    // Forzamos el próximo cobro a un mes ya vencido.
    await credits.setCuotaManejoNextCharge(id, DateTime(2026, 5, 15));

    final created = await service.chargeDueCardFees(today: DateTime(2026, 6, 1));
    expect(created, 1);

    expect(await balanceOf(id), 835000); // 800.000 + 35.000

    final txs = await db.select(db.transactions).get();
    expect(txs.length, 1);
    expect(txs.single.type, TransactionType.expense);
    expect(txs.single.amount, 35000);
    expect(txs.single.creditId, id);
    expect(txs.single.note, 'Cuota de manejo');

    // Se categorizó en "Comisiones y cargos".
    final feeCat = await (db.select(db.categories)
          ..where((c) => c.name.equals(kFeeCategoryName)))
        .getSingle();
    expect(txs.single.categoryId, feeCat.id);

    // Avanzó al siguiente mes (junio).
    expect(await nextChargeMonth(id), 6);
  });

  test('idempotente: re-correr el mismo día no vuelve a cobrar', () async {
    final id = await makeCard(cuotaManejo: 35000);
    await credits.setCuotaManejoNextCharge(id, DateTime(2026, 5, 15));

    await service.chargeDueCardFees(today: DateTime(2026, 6, 1));
    final again = await service.chargeDueCardFees(today: DateTime(2026, 6, 1));
    expect(again, 0);
    expect((await db.select(db.transactions).get()).length, 1);
  });

  test('serializado: dos pasadas solapadas no duplican el cobro', () async {
    final id = await makeCard(cuotaManejo: 35000, cutDay: 15);
    await credits.setCuotaManejoNextCharge(id, DateTime(2026, 5, 15));

    // Boot y resume pueden solaparse: disparamos dos sin esperar la primera.
    final f1 = service.chargeDueCardFees(today: DateTime(2026, 6, 1));
    final f2 = service.chargeDueCardFees(today: DateTime(2026, 6, 1));
    await Future.wait([f1, f2]);

    // Un solo cobro real, no dos.
    expect((await db.select(db.transactions).get()).length, 1);
    expect(await balanceOf(id), 835000);
  });

  test('catch-up: cobra un mes por cada periodo perdido', () async {
    final id = await makeCard(cuotaManejo: 35000, cutDay: 15);
    await credits.setCuotaManejoNextCharge(id, DateTime(2026, 3, 15));

    final created = await service.chargeDueCardFees(today: DateTime(2026, 6, 1));
    expect(created, 3); // marzo, abril, mayo
    expect(await balanceOf(id), 800000 + 35000 * 3);
    expect(await nextChargeMonth(id), 6);
  });

  test('una tarjeta sin cuota de manejo no se cobra', () async {
    await makeCard(cuotaManejo: null);
    final created = await service.chargeDueCardFees(today: DateTime(2026, 6, 1));
    expect(created, 0);
    expect(await db.select(db.transactions).get(), isEmpty);
  });

  test('totalMonthlyCardFees suma solo tarjetas con cuota', () async {
    await makeCard(cuotaManejo: 35000);
    await makeCard(cuotaManejo: null);
    await credits.createLoan(
      name: 'Carro',
      principal: 5000000,
      tasaEa: 0.2,
      termMonths: 36,
    );
    final all = await credits.watchActiveCredits().first;
    expect(totalMonthlyCardFees(all), 35000);
  });
}
