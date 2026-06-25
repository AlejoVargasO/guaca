import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/features/debts/data/credit_repository.dart';
import 'package:guaca/features/debts/presentation/debt_format.dart';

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

  test('updateCard edita la tarjeta sin perder su id/historial (H10)', () async {
    final id = await repo.createCard(
      name: 'Visa',
      currentBalance: 1000000,
      tasaEa: 0.25,
      minPaymentType: MinPaymentType.percentOfBalance,
      minPaymentValue: 0.04,
    );
    await repo.updateCard(
      id: id,
      name: 'Visa Bancolombia',
      currentBalance: 1200000,
      tasaEa: 0.2879,
      minPaymentType: MinPaymentType.percentOfBalance,
      minPaymentValue: 0.05,
      minPaymentFloor: 50000,
      modality: CreditModality.bajoMonto,
    );
    final c = (await repo.watchActiveCredits().first).single;
    expect(c.id, id); // mismo registro
    expect(c.name, 'Visa Bancolombia');
    expect(c.tasaEa, 0.2879);
    expect(c.minPaymentFloor, 50000);
    expect(c.modality, CreditModality.bajoMonto);
  });

  test('reopen devuelve un crédito saldado a activos', () async {
    final id = await repo.createCard(
      name: 'Visa',
      currentBalance: 100000,
      tasaEa: 0.28,
      minPaymentType: MinPaymentType.fixedAmount,
      minPaymentValue: 50000,
    );
    await repo.registerPayment(id, 100000); // se salda
    expect(await repo.watchActiveCredits().first, isEmpty);
    expect((await repo.watchSettledCredits().first).length, 1);

    await repo.reopen(id);
    expect((await repo.watchActiveCredits().first).length, 1);
    expect(await repo.watchSettledCredits().first, isEmpty);
  });

  test('updateBalance corrige el saldo a mano', () async {
    final id = await repo.createCard(
      name: 'Visa',
      currentBalance: 1000000,
      tasaEa: 0.28,
      minPaymentType: MinPaymentType.percentOfBalance,
      minPaymentValue: 0.04,
    );
    await repo.updateBalance(id, 1350000); // subió con consumos del mes
    expect((await repo.watchActiveCredits().first).single.currentBalance,
        1350000);
  });

  test('usuraCeilingFor elige el techo correcto por modalidad', () async {
    final consumoId = await repo.createCard(
      name: 'Consumo',
      currentBalance: 100,
      tasaEa: 0.30,
      minPaymentType: MinPaymentType.percentOfBalance,
      minPaymentValue: 0.04,
      modality: CreditModality.consumo,
    );
    final bajoId = await repo.createCard(
      name: 'Bajo monto',
      currentBalance: 100,
      tasaEa: 0.35,
      minPaymentType: MinPaymentType.percentOfBalance,
      minPaymentValue: 0.04,
      modality: CreditModality.bajoMonto,
    );
    final credits = await repo.watchActiveCredits().first;
    final consumoCard = credits.firstWhere((c) => c.id == consumoId);
    final bajoCard = credits.firstWhere((c) => c.id == bajoId);

    expect(usuraCeilingFor(consumoCard, consumo: 0.2879, bajoMonto: 0.4140),
        0.2879);
    expect(
        usuraCeilingFor(bajoCard, consumo: 0.2879, bajoMonto: 0.4140), 0.4140);
  });

  group('ciclo de vida de la cuota de manejo', () {
    Future<Credit> read(int id) =>
        (db.select(db.credits)..where((c) => c.id.equals(id))).getSingle();

    test('crear con cuota agenda el primer cobro a futuro', () async {
      final id = await repo.createCard(
        name: 'Visa',
        currentBalance: 800000,
        tasaEa: 0.28,
        cutDay: 15,
        minPaymentType: MinPaymentType.percentOfBalance,
        minPaymentValue: 0.04,
        cuotaManejo: 35000,
      );
      final c = await read(id);
      expect(c.cuotaManejo, 35000);
      // Estrictamente futuro y en el día de corte (15).
      expect(c.cuotaManejoNextCharge, isNotNull);
      expect(c.cuotaManejoNextCharge!.isAfter(DateTime.now()), isTrue);
      expect(c.cuotaManejoNextCharge!.day, 15);
    });

    test('crear sin cuota no agenda cobro', () async {
      final id = await repo.createCard(
        name: 'Nu',
        currentBalance: 0,
        tasaEa: 0.28,
        minPaymentType: MinPaymentType.percentOfBalance,
        minPaymentValue: 0.04,
      );
      final c = await read(id);
      expect(c.cuotaManejo, isNull);
      expect(c.cuotaManejoNextCharge, isNull);
    });

    test('activar la cuota al editar agenda el cobro; desactivar lo borra',
        () async {
      final id = await repo.createCard(
        name: 'Visa',
        currentBalance: 800000,
        tasaEa: 0.28,
        cutDay: 10,
        minPaymentType: MinPaymentType.percentOfBalance,
        minPaymentValue: 0.04,
      );
      expect((await read(id)).cuotaManejoNextCharge, isNull);

      // Activar.
      await repo.updateCard(
        id: id,
        name: 'Visa',
        currentBalance: 800000,
        tasaEa: 0.28,
        cutDay: 10,
        minPaymentType: MinPaymentType.percentOfBalance,
        minPaymentValue: 0.04,
        cuotaManejo: 35000,
      );
      final activated = await read(id);
      expect(activated.cuotaManejo, 35000);
      expect(activated.cuotaManejoNextCharge, isNotNull);

      // Desactivar (cuota 0/null) borra el calendario.
      await repo.updateCard(
        id: id,
        name: 'Visa',
        currentBalance: 800000,
        tasaEa: 0.28,
        cutDay: 10,
        minPaymentType: MinPaymentType.percentOfBalance,
        minPaymentValue: 0.04,
        cuotaManejo: null,
      );
      final deactivated = await read(id);
      expect(deactivated.cuotaManejo, isNull);
      expect(deactivated.cuotaManejoNextCharge, isNull);
    });

    test('registerPayment NO salda una tarjeta con cuota de manejo', () async {
      final id = await repo.createCard(
        name: 'Visa',
        currentBalance: 100000,
        tasaEa: 0.28,
        minPaymentType: MinPaymentType.percentOfBalance,
        minPaymentValue: 0.04,
        cuotaManejo: 35000,
      );
      await repo.registerPayment(id, 100000); // paga todo el rotativo
      final active = await repo.watchActiveCredits().first;
      expect(active.length, 1); // sigue activa (el banco la sigue cobrando)
      expect(active.single.currentBalance, 0);
      expect(active.single.isPaid, isFalse);
    });

    test('cambiar solo el monto conserva el calendario en curso', () async {
      final id = await repo.createCard(
        name: 'Visa',
        currentBalance: 800000,
        tasaEa: 0.28,
        cutDay: 15,
        minPaymentType: MinPaymentType.percentOfBalance,
        minPaymentValue: 0.04,
        cuotaManejo: 35000,
      );
      // Fijamos un calendario conocido para detectar si se reinicia.
      await repo.setCuotaManejoNextCharge(id, DateTime(2026, 9, 15));
      await repo.updateCard(
        id: id,
        name: 'Visa',
        currentBalance: 800000,
        tasaEa: 0.28,
        cutDay: 15,
        minPaymentType: MinPaymentType.percentOfBalance,
        minPaymentValue: 0.04,
        cuotaManejo: 40000, // solo cambia el monto
      );
      final c = await read(id);
      expect(c.cuotaManejo, 40000);
      expect(c.cuotaManejoNextCharge, DateTime(2026, 9, 15)); // intacto
    });
  });
}
