// `hide isNull, isNotNull`: drift y flutter_test exportan ambos; aquí usamos los
// matchers de los tests.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/debts/data/credit_repository.dart';
import 'package:guaca/features/debts/data/installment_repository.dart';
import 'package:guaca/features/debts/domain/installment_plan.dart';
import 'package:guaca/features/transactions/data/transaction_repository.dart';

void main() {
  late AppDatabase db;
  late TransactionRepository txRepo;
  late InstallmentRepository planRepo;
  late CreditRepository creditRepo;
  late int bankId;
  late int cardId;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    txRepo = TransactionRepository(db);
    planRepo = InstallmentRepository(db);
    creditRepo = CreditRepository(db);
    bankId = await db.into(db.accounts).insert(
          AccountsCompanion.insert(
            name: 'Banco',
            type: AccountType.cuentaBancaria,
            balance: const Value(2000000),
          ),
        );
    cardId = await db.into(db.credits).insert(
          CreditsCompanion.insert(
            type: CreditType.creditCard,
            name: 'Visa',
            currentBalance: 0,
            tasaEa: 0.28,
            creditLimit: const Value(3000000),
          ),
        );
  });

  tearDown(() => db.close());

  Future<int> bankBalance() async =>
      (await (db.select(db.accounts)..where((a) => a.id.equals(bankId)))
              .getSingle())
          .balance;

  Future<InstallmentPurchase> planOf(int id) =>
      (db.select(db.installmentPurchases)..where((p) => p.id.equals(id)))
          .getSingle();

  Future<int> cardDebt() async =>
      (await (db.select(db.credits)..where((c) => c.id.equals(cardId)))
              .getSingle())
          .currentBalance;

  /// Crea un plan MSI de $1.200.000 a 12 cuotas (cuota $100.000).
  Future<int> makeMsiPlan() => planRepo.createPlan(
        creditId: cardId,
        description: 'Nevera',
        principal: 1200000,
        installments: 12,
        purchaseDate: DateTime(2026, 6, 10),
      );

  /// Registra una cuota: un gasto desde el banco que avanza el plan.
  Future<int> payCuota(int planId, {int amount = 100000}) =>
      txRepo.createTransaction(
        type: TransactionType.expense,
        amount: amount,
        accountId: bankId,
        installmentPurchaseId: planId,
        date: DateTime(2026, 7, 10),
      );

  group('crear plan', () {
    test('no mueve el saldo del banco ni la deuda rotativa de la tarjeta',
        () async {
      await makeMsiPlan();
      expect(await bankBalance(), 2000000); // intacto
      expect(await cardDebt(), 0); // el rotativo no se toca
    });

    test('el pendiente arranca en el principal', () async {
      final id = await makeMsiPlan();
      expect(remainingBalance(await planOf(id)), const Money(1200000));
    });

    test('rechaza principal o cuotas no positivos', () async {
      expect(
        () => planRepo.createPlan(
            creditId: cardId,
            description: 'X',
            principal: 0,
            installments: 12,
            purchaseDate: DateTime(2026, 6, 10)),
        throwsArgumentError,
      );
      expect(
        () => planRepo.createPlan(
            creditId: cardId,
            description: 'X',
            principal: 1000,
            installments: 0,
            purchaseDate: DateTime(2026, 6, 10)),
        throwsArgumentError,
      );
    });
  });

  group('pagar una cuota (doble efecto)', () {
    test('baja el banco por la cuota Y avanza el plan', () async {
      final id = await makeMsiPlan();
      await payCuota(id);
      expect(await bankBalance(), 1900000); // −100.000
      final p = await planOf(id);
      expect(p.installmentsPaid, 1);
      expect(remainingBalance(p), const Money(1100000)); // pendiente bajó
      expect(await cardDebt(), 0); // el rotativo NUNCA se toca con una cuota
    });

    test('la cuota cuenta como gasto (expense) con su categoría', () async {
      final id = await makeMsiPlan();
      final txId = await payCuota(id);
      final tx = await (db.select(db.transactions)
            ..where((t) => t.id.equals(txId)))
          .getSingle();
      expect(tx.type, TransactionType.expense); // cuenta en presupuesto/cubos
      expect(tx.accountId, bankId);
      expect(tx.creditId, isNull); // la cuota NO es gasto-con-tarjeta
      expect(tx.installmentPurchaseId, id);
    });

    test('pagar las N cuotas deja pendiente 0 y marca el plan saldado', () async {
      final id = await makeMsiPlan();
      for (var i = 0; i < 12; i++) {
        await payCuota(id);
      }
      final p = await planOf(id);
      expect(p.installmentsPaid, 12);
      expect(p.isSettled, isTrue);
      expect(p.settledAt, isNotNull);
      expect(remainingBalance(p), Money.zero);
      expect(await bankBalance(), 2000000 - 1200000); // pagó todo el principal
    });
  });

  group('reversa (editar / borrar la cuota)', () {
    test('borrar una cuota devuelve el banco y retrocede el plan', () async {
      final id = await makeMsiPlan();
      final txId = await payCuota(id);
      await txRepo.deleteTransaction(txId);
      expect(await bankBalance(), 2000000); // devuelto
      final p = await planOf(id);
      expect(p.installmentsPaid, 0);
      expect(remainingBalance(p), const Money(1200000));
    });

    test('borrar la última cuota reactiva un plan saldado', () async {
      final id = await makeMsiPlan();
      int? lastTx;
      for (var i = 0; i < 12; i++) {
        lastTx = await payCuota(id);
      }
      expect((await planOf(id)).isSettled, isTrue);
      await txRepo.deleteTransaction(lastTx!);
      final p = await planOf(id);
      expect(p.isSettled, isFalse); // reactivado
      expect(p.settledAt, isNull);
      expect(p.installmentsPaid, 11);
    });

    test('editar la fecha/cuenta de una cuota (mismo monto) no duplica el plan',
        () async {
      final id = await makeMsiPlan();
      final txId = await payCuota(id);
      // Corrige solo la fecha; el monto sigue siendo la cuota → válido.
      await txRepo.updateTransaction(
        id: txId,
        type: TransactionType.expense,
        amount: 100000,
        accountId: bankId,
        installmentPurchaseId: id,
        date: DateTime(2026, 8, 10),
      );
      expect(await bankBalance(), 1900000);
      expect((await planOf(id)).installmentsPaid, 1); // no se duplica
    });

    test('cambiar una cuota a un gasto normal retrocede el plan', () async {
      final id = await makeMsiPlan();
      final txId = await payCuota(id);
      // El usuario quita el vínculo con el plan (ya no es una cuota).
      await txRepo.updateTransaction(
        id: txId,
        type: TransactionType.expense,
        amount: 100000,
        accountId: bankId,
        date: DateTime(2026, 7, 10),
      );
      expect((await planOf(id)).installmentsPaid, 0); // el plan se devolvió
      expect(await bankBalance(), 1900000); // sigue siendo un gasto desde el banco
    });
  });

  group('guards / integridad', () {
    test('rechaza pagar una cuota de más (la N+1) y NO mueve el banco', () async {
      final id = await planRepo.createPlan(
        creditId: cardId,
        description: 'Mini',
        principal: 200000,
        installments: 2,
        purchaseDate: DateTime(2026, 6, 10),
      );
      await payCuota(id, amount: 100000);
      await payCuota(id, amount: 100000); // saldado (2/2)
      expect((await planOf(id)).isSettled, isTrue);
      final balanceAntes = await bankBalance();
      // Intentar una 3ª cuota debe lanzar y NO dejar rastro (rollback atómico).
      await expectLater(
          payCuota(id, amount: 100000), throwsA(isA<ArgumentError>()));
      expect(await bankBalance(), balanceAntes); // banco intacto
      // No quedó una 3ª transacción colgada.
      final cuotas = await (db.select(db.transactions)
            ..where((t) => t.installmentPurchaseId.equals(id)))
          .get();
      expect(cuotas.length, 2);
    });

    test('rechaza installmentPurchaseId en un movimiento que no es gasto-cuenta',
        () async {
      final id = await makeMsiPlan();
      // Con tarjeta como lado (creditId) en vez de cuenta → inválido.
      expect(
        () => txRepo.createTransaction(
          type: TransactionType.expense,
          amount: 100000,
          creditId: cardId,
          installmentPurchaseId: id,
          date: DateTime(2026, 7, 10),
        ),
        throwsArgumentError,
      );
    });

    test('rechaza una cuota con monto != la próxima cuota (sin mover nada)',
        () async {
      final id = await makeMsiPlan();
      await expectLater(
          payCuota(id, amount: 120000), throwsA(isA<ArgumentError>()));
      expect(await bankBalance(), 2000000); // banco intacto (rollback)
      expect((await planOf(id)).installmentsPaid, 0); // plan intacto
    });

    test('valida la cuota con interés contra el calendario (la última difiere)',
        () async {
      // 1.000.000 / 3 con interés: las cuotas no son iguales y la última absorbe
      // el residuo → el monto se valida contra nextInstallmentAmount, no contra
      // un valor fijo.
      final id = await planRepo.createPlan(
        creditId: cardId,
        description: 'Compra',
        principal: 1000000,
        installments: 3,
        tasaEa: 0.24,
        purchaseDate: DateTime(2026, 6, 10),
      );
      final cuota1 = nextInstallmentAmount(await planOf(id)).pesos;
      // El monto correcto pasa; uno arbitrario se rechaza.
      await expectLater(
          payCuota(id, amount: cuota1 + 1), throwsA(isA<ArgumentError>()));
      await payCuota(id, amount: cuota1); // exacto → OK
      expect((await planOf(id)).installmentsPaid, 1);
    });
  });

  group('borrado de plan / tarjeta', () {
    test('borrar el plan deja las cuotas como gastos normales (SetNull)',
        () async {
      final id = await makeMsiPlan();
      final txId = await payCuota(id);
      await planRepo.deletePlan(id);
      final tx = await (db.select(db.transactions)
            ..where((t) => t.id.equals(txId)))
          .getSingle();
      expect(tx.installmentPurchaseId, isNull); // SetNull
      expect(tx.accountId, bankId); // conserva el gasto
      expect(await bankBalance(), 1900000); // el banco no cambia al borrar el plan
    });

    test('no se puede borrar una tarjeta con planes a cuotas', () async {
      await makeMsiPlan();
      final card = await (db.select(db.credits)
            ..where((c) => c.id.equals(cardId)))
          .getSingle();
      await expectLater(
          creditRepo.deleteCredit(card), throwsA(isA<StateError>()));
    });
  });

  group('saldar la tarjeta vs. planes activos', () {
    Future<int> cardWithRotativo(int balance) => db.into(db.credits).insert(
          CreditsCompanion.insert(
            type: CreditType.creditCard,
            name: 'Otra',
            currentBalance: balance,
            tasaEa: 0.28,
          ),
        );

    Future<Credit> creditOf(int id) =>
        (db.select(db.credits)..where((c) => c.id.equals(id))).getSingle();

    test('pagar el rotativo a 0 NO salda la tarjeta si tiene un plan activo',
        () async {
      final id = await cardWithRotativo(200000);
      await planRepo.createPlan(
        creditId: id,
        description: 'TV',
        principal: 600000,
        installments: 6,
        purchaseDate: DateTime(2026, 6, 10),
      );
      // Pago del rotativo (transfer banco → tarjeta) que lo lleva a 0.
      await txRepo.createTransfer(
        amount: 200000,
        fromAccountId: bankId,
        toCreditId: id,
        date: DateTime(2026, 7, 1),
      );
      final c = await creditOf(id);
      expect(c.currentBalance, 0);
      expect(c.isPaid, isFalse); // sigue activa: aún debe el plan
    });

    test('pagar el rotativo a 0 SÍ salda la tarjeta si no tiene planes', () async {
      final id = await cardWithRotativo(200000);
      await txRepo.createTransfer(
        amount: 200000,
        fromAccountId: bankId,
        toCreditId: id,
        date: DateTime(2026, 7, 1),
      );
      final c = await creditOf(id);
      expect(c.isPaid, isTrue); // comportamiento normal de Etapa 2
    });

    test('registerPayment respeta la misma regla (no salda con plan activo)',
        () async {
      final id = await cardWithRotativo(200000);
      await planRepo.createPlan(
        creditId: id,
        description: 'TV',
        principal: 600000,
        installments: 6,
        purchaseDate: DateTime(2026, 6, 10),
      );
      await creditRepo.registerPayment(id, 200000);
      final c = await creditOf(id);
      expect(c.isPaid, isFalse);
    });
  });

  group('createPlan: solo sobre tarjeta activa', () {
    test('rechaza colgar un plan de un préstamo', () async {
      final loanId = await db.into(db.credits).insert(CreditsCompanion.insert(
            type: CreditType.loan,
            name: 'Crédito carro',
            currentBalance: 5000000,
            tasaEa: 0.18,
          ));
      await expectLater(
        planRepo.createPlan(
            creditId: loanId,
            description: 'X',
            principal: 1000000,
            installments: 12,
            purchaseDate: DateTime(2026, 6, 10)),
        throwsA(isA<StateError>()),
      );
    });

    test('rechaza colgar un plan de una tarjeta saldada', () async {
      final settledId = await db.into(db.credits).insert(
            CreditsCompanion.insert(
              type: CreditType.creditCard,
              name: 'Visa vieja',
              currentBalance: 0,
              tasaEa: 0.28,
              isPaid: const Value(true),
            ),
          );
      await expectLater(
        planRepo.createPlan(
            creditId: settledId,
            description: 'X',
            principal: 1000000,
            installments: 12,
            purchaseDate: DateTime(2026, 6, 10)),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('updatePlan', () {
    test('rechaza cambiar principal, cuotas o tasa con cuotas pagadas',
        () async {
      final id = await makeMsiPlan();
      await payCuota(id); // 1 pagada
      // Principal.
      await expectLater(
        planRepo.updatePlan(
            id: id,
            description: 'Nevera',
            principal: 1500000,
            installments: 12,
            tasaEa: 0),
        throwsA(isA<StateError>()),
      );
      // Tasa (MSI → con interés reescribiría el calendario).
      await expectLater(
        planRepo.updatePlan(
            id: id,
            description: 'Nevera',
            principal: 1200000,
            installments: 12,
            tasaEa: 0.24),
        throwsA(isA<StateError>()),
      );
    });

    test('permite editar descripción/categoría sin cuotas pagadas', () async {
      final id = await makeMsiPlan();
      await planRepo.updatePlan(
          id: id,
          description: 'Nevera nueva',
          principal: 1200000,
          installments: 12,
          tasaEa: 0);
      expect((await planOf(id)).description, 'Nevera nueva');
    });
  });
}
