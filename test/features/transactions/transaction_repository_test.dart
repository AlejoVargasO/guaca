// `hide isNull, isNotNull`: drift y flutter_test exportan ambos; aquí usamos los
// matchers de los tests (el repo no construye expresiones SQL en este archivo).
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/transactions/data/transaction_repository.dart';

void main() {
  late AppDatabase db;
  late TransactionRepository repo;
  late int accountId;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = TransactionRepository(db);
    accountId = await db.into(db.accounts).insert(
          AccountsCompanion.insert(
            name: 'Efectivo',
            type: AccountType.efectivo,
            balance: const Value(100000),
          ),
        );
  });

  tearDown(() => db.close());

  Future<int> balanceOf(int id) async {
    final account =
        await (db.select(db.accounts)..where((a) => a.id.equals(id)))
            .getSingle();
    return account.balance;
  }

  Future<Credit> creditOf(int id) =>
      (db.select(db.credits)..where((c) => c.id.equals(id))).getSingle();
  Future<int> debtOf(int id) async => (await creditOf(id)).currentBalance;

  /// Crea una tarjeta de crédito con [debt] de deuda inicial.
  Future<int> makeCard({required int debt}) => db.into(db.credits).insert(
        CreditsCompanion.insert(
          type: CreditType.creditCard,
          name: 'Visa',
          currentBalance: debt,
          tasaEa: 0.28,
        ),
      );

  test('un gasto resta del saldo', () async {
    await repo.createTransaction(
      type: TransactionType.expense,
      amount: 30000,
      accountId: accountId,
      date: DateTime(2026, 6, 1),
    );
    expect(await balanceOf(accountId), 70000);
  });

  test('un ingreso suma al saldo', () async {
    await repo.createTransaction(
      type: TransactionType.income,
      amount: 50000,
      accountId: accountId,
      date: DateTime(2026, 6, 1),
    );
    expect(await balanceOf(accountId), 150000);
  });

  test('borrar un movimiento revierte su efecto sobre el saldo', () async {
    final id = await repo.createTransaction(
      type: TransactionType.expense,
      amount: 30000,
      accountId: accountId,
      date: DateTime(2026, 6, 1),
    );
    expect(await balanceOf(accountId), 70000);

    await repo.deleteTransaction(id);
    expect(await balanceOf(accountId), 100000);
  });

  test('editar el monto ajusta el saldo correctamente', () async {
    final id = await repo.createTransaction(
      type: TransactionType.expense,
      amount: 30000,
      accountId: accountId,
      date: DateTime(2026, 6, 1),
    );
    expect(await balanceOf(accountId), 70000);

    await repo.updateTransaction(
      id: id,
      type: TransactionType.expense,
      amount: 50000,
      accountId: accountId,
      date: DateTime(2026, 6, 1),
    );
    expect(await balanceOf(accountId), 50000);
  });

  test('editar y cambiar de cuenta mueve el efecto entre cuentas', () async {
    final otherId = await db.into(db.accounts).insert(
          AccountsCompanion.insert(
            name: 'Nequi',
            type: AccountType.billetera,
            balance: const Value(0),
          ),
        );

    final id = await repo.createTransaction(
      type: TransactionType.expense,
      amount: 20000,
      accountId: accountId,
      date: DateTime(2026, 6, 1),
    );
    expect(await balanceOf(accountId), 80000);

    // Mover el mismo gasto a la otra cuenta.
    await repo.updateTransaction(
      id: id,
      type: TransactionType.expense,
      amount: 20000,
      accountId: otherId,
      date: DateTime(2026, 6, 1),
    );

    // La primera cuenta vuelve a su saldo original; la otra recibe el gasto.
    expect(await balanceOf(accountId), 100000);
    expect(await balanceOf(otherId), -20000);
  });

  test('cambiar de gasto a ingreso invierte el efecto', () async {
    final id = await repo.createTransaction(
      type: TransactionType.expense,
      amount: 40000,
      accountId: accountId,
      date: DateTime(2026, 6, 1),
    );
    expect(await balanceOf(accountId), 60000);

    await repo.updateTransaction(
      id: id,
      type: TransactionType.income,
      amount: 40000,
      accountId: accountId,
      date: DateTime(2026, 6, 1),
    );
    // Revierte −40000 (vuelve a 100000) y aplica +40000 → 140000.
    expect(await balanceOf(accountId), 140000);
  });

  test('watchRecent devuelve los más recientes primero y respeta el límite',
      () async {
    // Siete movimientos en meses distintos (enero..julio de 2026).
    for (var i = 1; i <= 7; i++) {
      await repo.createTransaction(
        type: TransactionType.expense,
        amount: 1000 * i,
        accountId: accountId,
        date: DateTime(2026, i, 15),
      );
    }

    final recent = await repo.watchRecent(limit: 5).first;

    // Respeta el límite.
    expect(recent.length, 5);
    // El más reciente es julio (mes 7), monto 7000.
    expect(recent.first.transaction.amount, 7000);
    // Está ordenado de más reciente a más antiguo.
    final dates = recent.map((v) => v.transaction.date).toList();
    for (var i = 0; i + 1 < dates.length; i++) {
      expect(dates[i].isBefore(dates[i + 1]), isFalse);
    }
    // Trae la cuenta vía join (no es null en un gasto desde cuenta).
    expect(recent.first.account!.name, 'Efectivo');
  });

  test('el repositorio rechaza montos <= 0 (defensa en profundidad)', () async {
    expect(
      () => repo.createTransaction(
        type: TransactionType.expense,
        amount: 0,
        accountId: accountId,
        date: DateTime(2026, 6, 1),
      ),
      throwsArgumentError,
    );
    expect(
      () => repo.createTransaction(
        type: TransactionType.expense,
        amount: -100,
        accountId: accountId,
        date: DateTime(2026, 6, 1),
      ),
      throwsArgumentError,
    );
  });

  test('watchMonth y watchRecent excluyen los movimientos de cuentas archivadas',
      () async {
    final archivedId = await db.into(db.accounts).insert(
          AccountsCompanion.insert(
            name: 'Vieja',
            type: AccountType.billetera,
            balance: const Value(0),
            archived: const Value(true),
          ),
        );
    await repo.createTransaction(
      type: TransactionType.expense,
      amount: 5000,
      accountId: archivedId,
      date: DateTime(2026, 6, 5),
    );
    await repo.createTransaction(
      type: TransactionType.expense,
      amount: 7000,
      accountId: accountId,
      date: DateTime(2026, 6, 6),
    );

    final month = await repo.watchMonth(2026, 6).first;
    expect(month.length, 1);
    expect(month.first.transaction.amount, 7000);

    final recent = await repo.watchRecent(limit: 10).first;
    expect(recent.every((v) => v.account!.id == accountId), isTrue);
  });

  test('una transferencia resta del origen y suma al destino', () async {
    final destinoId = await db.into(db.accounts).insert(
          AccountsCompanion.insert(
            name: 'Efectivo',
            type: AccountType.efectivo,
            balance: const Value(0),
          ),
        );

    await repo.createTransfer(
      amount: 40000,
      fromAccountId: accountId, // saldo 100.000
      toAccountId: destinoId, // saldo 0
      date: DateTime(2026, 6, 1),
    );

    // El total NO cambia (no es ingreso ni gasto): solo se mueve.
    expect(await balanceOf(accountId), 60000);
    expect(await balanceOf(destinoId), 40000);
  });

  test('borrar una transferencia revierte AMBOS saldos', () async {
    final destinoId = await db.into(db.accounts).insert(
          AccountsCompanion.insert(
            name: 'Efectivo',
            type: AccountType.efectivo,
            balance: const Value(0),
          ),
        );
    final id = await repo.createTransfer(
      amount: 40000,
      fromAccountId: accountId,
      toAccountId: destinoId,
      date: DateTime(2026, 6, 1),
    );
    expect(await balanceOf(accountId), 60000);
    expect(await balanceOf(destinoId), 40000);

    await repo.deleteTransaction(id);
    expect(await balanceOf(accountId), 100000);
    expect(await balanceOf(destinoId), 0);
  });

  test('editar una transferencia (monto y destino) reajusta los tres saldos',
      () async {
    final destinoA = await db.into(db.accounts).insert(
          AccountsCompanion.insert(
            name: 'Efectivo',
            type: AccountType.efectivo,
            balance: const Value(0),
          ),
        );
    final destinoB = await db.into(db.accounts).insert(
          AccountsCompanion.insert(
            name: 'Nequi',
            type: AccountType.billetera,
            balance: const Value(0),
          ),
        );
    final id = await repo.createTransfer(
      amount: 40000,
      fromAccountId: accountId,
      toAccountId: destinoA,
      date: DateTime(2026, 6, 1),
    );
    expect(await balanceOf(accountId), 60000);
    expect(await balanceOf(destinoA), 40000);

    // Cambia el monto a 25.000 y el destino a otra cuenta: el destino viejo
    // recupera su saldo y el nuevo recibe el monto nuevo.
    await repo.updateTransaction(
      id: id,
      type: TransactionType.transfer,
      amount: 25000,
      accountId: accountId,
      toAccountId: destinoB,
      date: DateTime(2026, 6, 1),
    );
    expect(await balanceOf(accountId), 75000); // 100.000 − 25.000
    expect(await balanceOf(destinoA), 0); // revertido
    expect(await balanceOf(destinoB), 25000);
  });

  test('rechaza transferir a la misma cuenta', () async {
    expect(
      () => repo.createTransfer(
        amount: 10000,
        fromAccountId: accountId,
        toAccountId: accountId,
        date: DateTime(2026, 6, 1),
      ),
      throwsArgumentError,
    );
  });

  test('una transferencia trae su cuenta destino vía join (toAccount)',
      () async {
    final destinoId = await db.into(db.accounts).insert(
          AccountsCompanion.insert(
            name: 'Efectivo',
            type: AccountType.efectivo,
            balance: const Value(0),
          ),
        );
    await repo.createTransfer(
      amount: 15000,
      fromAccountId: accountId,
      toAccountId: destinoId,
      date: DateTime(2026, 6, 7),
    );

    final month = await repo.watchMonth(2026, 6).first;
    final transfer = month.firstWhere(
        (v) => v.transaction.type == TransactionType.transfer);
    expect(transfer.account!.name, 'Efectivo'); // origen (la cuenta del setUp)
    expect(transfer.toAccount?.name, 'Efectivo'); // destino
    expect(transfer.account!.id, accountId);
    expect(transfer.toAccount?.id, destinoId);
  });

  test('watchRecent desempata por id descendente en la misma fecha', () async {
    // Tres movimientos en la MISMA fecha exacta: el orden debe ser estable y
    // determinista por id (el más nuevo primero), no quedar al azar.
    final sameDate = DateTime(2026, 6, 10);
    final firstId = await repo.createTransaction(
        type: TransactionType.expense,
        amount: 1000,
        accountId: accountId,
        date: sameDate);
    final secondId = await repo.createTransaction(
        type: TransactionType.expense,
        amount: 2000,
        accountId: accountId,
        date: sameDate);
    final thirdId = await repo.createTransaction(
        type: TransactionType.expense,
        amount: 3000,
        accountId: accountId,
        date: sameDate);

    final recent = await repo.watchRecent(limit: 10).first;
    final ids = recent.map((v) => v.transaction.id).toList();

    expect(ids, [thirdId, secondId, firstId]);
  });

  test('un gasto con tarjeta se lee con su credit y sin cuenta (lado-tarjeta)',
      () async {
    final cardId = await db.into(db.credits).insert(
          CreditsCompanion.insert(
            type: CreditType.creditCard,
            name: 'Visa',
            currentBalance: 0,
            tasaEa: 0.28,
          ),
        );
    // Insertado directo: el repositorio todavía no crea gastos con tarjeta (eso
    // llega en el sub-paso 3); aquí se valida solo la LECTURA (join + getters).
    await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            type: TransactionType.expense,
            amount: 80000,
            creditId: Value(cardId), // sin accountId (un gasto con tarjeta)
            date: DateTime(2026, 6, 15),
          ),
        );

    final month = await repo.watchMonth(2026, 6).first;
    final gasto = month.firstWhere((v) => v.transaction.creditId != null);
    expect(gasto.account, isNull); // no tiene cuenta
    expect(gasto.credit?.name, 'Visa'); // la tarjeta viene por el join
    expect(gasto.sourceName, 'Visa'); // el "lado" para mostrar
    expect(gasto.isCardSource, isTrue);

    // No se filtra por cuenta archivada (no tiene cuenta): sale en recientes.
    final recent = await repo.watchRecent(limit: 10).first;
    expect(recent.any((v) => v.credit?.name == 'Visa'), isTrue);
  });

  test('un pago de tarjeta se lee con la tarjeta destino (toCredit)', () async {
    final cardId = await db.into(db.credits).insert(
          CreditsCompanion.insert(
            type: CreditType.creditCard,
            name: 'Mastercard',
            currentBalance: 200000,
            tasaEa: 0.28,
          ),
        );
    await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            type: TransactionType.transfer,
            amount: 50000,
            accountId: Value(accountId), // origen: la cuenta del setUp
            toCreditId: Value(cardId), // destino: la tarjeta (pago)
            date: DateTime(2026, 6, 16),
          ),
        );

    final pago = (await repo.watchMonth(2026, 6).first)
        .firstWhere((v) => v.transaction.toCreditId != null);
    expect(pago.account?.name, 'Efectivo'); // el origen sí es una cuenta
    expect(pago.toAccount, isNull); // el destino no es una cuenta
    expect(pago.toCredit?.name, 'Mastercard'); // sino la tarjeta, vía join
    expect(pago.destinationName, 'Mastercard');
    expect(pago.isCardDestination, isTrue);
  });

  test('comprar con tarjeta SUBE la deuda y borrar el gasto la baja', () async {
    final cardId = await makeCard(debt: 100000);
    final gastoId = await repo.createTransaction(
      type: TransactionType.expense,
      amount: 50000,
      creditId: cardId, // sin accountId: gasto con tarjeta
      date: DateTime(2026, 6, 1),
    );
    expect(await debtOf(cardId), 150000); // 100.000 + 50.000
    expect(await balanceOf(accountId), 100000); // ninguna cuenta se tocó

    await repo.deleteTransaction(gastoId);
    expect(await debtOf(cardId), 100000); // revertido
  });

  test('pagar la tarjeta desde una cuenta baja el banco Y la deuda', () async {
    final cardId = await makeCard(debt: 200000);
    final pagoId = await repo.createTransfer(
      amount: 80000,
      fromAccountId: accountId,
      toCreditId: cardId, // destino tarjeta: un pago
      date: DateTime(2026, 6, 1),
    );
    expect(await balanceOf(accountId), 20000); // 100.000 − 80.000
    expect(await debtOf(cardId), 120000); // 200.000 − 80.000

    await repo.deleteTransaction(pagoId); // revierte ambos lados
    expect(await balanceOf(accountId), 100000);
    expect(await debtOf(cardId), 200000);
  });

  test('editar el monto de un gasto con tarjeta reajusta la deuda', () async {
    final cardId = await makeCard(debt: 100000);
    final id = await repo.createTransaction(
      type: TransactionType.expense,
      amount: 30000,
      creditId: cardId,
      date: DateTime(2026, 6, 1),
    );
    expect(await debtOf(cardId), 130000);

    await repo.updateTransaction(
      id: id,
      type: TransactionType.expense,
      amount: 50000,
      creditId: cardId,
      date: DateTime(2026, 6, 1),
    );
    // Revierte 30.000 (vuelve a 100.000) y aplica 50.000.
    expect(await debtOf(cardId), 150000);
  });

  test('cambiar un gasto de cuenta a tarjeta mueve el efecto', () async {
    final cardId = await makeCard(debt: 0);
    final id = await repo.createTransaction(
      type: TransactionType.expense,
      amount: 40000,
      accountId: accountId, // empieza como gasto desde cuenta
      date: DateTime(2026, 6, 1),
    );
    expect(await balanceOf(accountId), 60000); // 100.000 − 40.000
    expect(await debtOf(cardId), 0);

    // Mover el mismo gasto a la tarjeta (ahora es un gasto con tarjeta).
    await repo.updateTransaction(
      id: id,
      type: TransactionType.expense,
      amount: 40000,
      creditId: cardId,
      date: DateTime(2026, 6, 1),
    );
    expect(await balanceOf(accountId), 100000); // la cuenta se restaura
    expect(await debtOf(cardId), 40000); // la deuda sube
  });

  test('pagar toda la deuda salda la tarjeta; volver a comprar la reactiva',
      () async {
    final cardId = await makeCard(debt: 50000);
    await repo.createTransfer(
      amount: 50000,
      fromAccountId: accountId,
      toCreditId: cardId,
      date: DateTime(2026, 6, 1),
    );
    var c = await creditOf(cardId);
    expect(c.currentBalance, 0);
    expect(c.isPaid, isTrue); // saldada
    expect(c.settledAt, isNotNull);

    // Volver a comprar reactiva la tarjeta.
    await repo.createTransaction(
      type: TransactionType.expense,
      amount: 20000,
      creditId: cardId,
      date: DateTime(2026, 6, 2),
    );
    c = await creditOf(cardId);
    expect(c.currentBalance, 20000);
    expect(c.isPaid, isFalse); // reactivada
    expect(c.settledAt, isNull);
  });

  test('una tarjeta con cuota de manejo NO se salda al pagar todo el rotativo',
      () async {
    final cardId = await db.into(db.credits).insert(CreditsCompanion.insert(
          type: CreditType.creditCard,
          name: 'Visa',
          currentBalance: 50000,
          tasaEa: 0.28,
          cuotaManejo: const Value(35000),
        ));
    await repo.createTransfer(
      amount: 50000,
      fromAccountId: accountId,
      toCreditId: cardId,
      date: DateTime(2026, 6, 1),
    );
    final c = await creditOf(cardId);
    expect(c.currentBalance, 0);
    // Sigue ACTIVA: el banco sigue cobrando la cuota cada mes; el barrido y el DTI
    // deben seguir viéndola (si se archivara, la cuota desaparecería en silencio).
    expect(c.isPaid, isFalse);
    expect(c.settledAt, isNull);
  });

  group('comisión y 4×1000 (costos ligados)', () {
    Future<int> feeCategoryId() async {
      final c = await (db.select(db.categories)
            ..where((x) => x.name.equals('Comisiones y cargos')))
          .getSingle();
      return c.id;
    }

    Future<int> makeBank({int balance = 1000000}) =>
        db.into(db.accounts).insert(AccountsCompanion.insert(
              name: 'Banco',
              type: AccountType.cuentaBancaria,
              balance: Value(balance),
            ));

    test('createTransfer con 4×1000 y comisión crea micro-gastos ligados y '
        'descuenta del origen', () async {
      final origin = await makeBank(balance: 1000000);
      final dest = await makeBank(balance: 0);
      final catId = await feeCategoryId();
      final id = await repo.createTransfer(
        amount: 500000,
        fromAccountId: origin,
        toAccountId: dest,
        date: DateTime(2026, 6, 1),
        medio: 'Bre-B',
        gmf: 2000,
        fee: 6301,
        feeCategoryId: catId,
      );
      // Origen: −500.000 (transfer) −2.000 (4×1000) −6.301 (comisión).
      expect(await balanceOf(origin), 1000000 - 500000 - 2000 - 6301);
      expect(await balanceOf(dest), 500000);

      final children = await (db.select(db.transactions)
            ..where((t) => t.linkedTransactionId.equals(id)))
          .get();
      expect(children.length, 2);
      expect(children.every((c) => c.type == TransactionType.expense), isTrue);
      expect(children.every((c) => c.accountId == origin), isTrue);
      expect(children.every((c) => c.categoryId == catId), isTrue);
      expect(children.map((c) => c.note).toSet(), {'4×1000', 'Comisión'});
      expect(children.map((c) => c.amount).toSet(), {2000, 6301});

      final parent = await (db.select(db.transactions)
            ..where((t) => t.id.equals(id)))
          .getSingle();
      expect(parent.medio, 'Bre-B');
    });

    test('borrar la transferencia borra sus costos ligados y restaura el origen',
        () async {
      final origin = await makeBank(balance: 1000000);
      final dest = await makeBank(balance: 0);
      final catId = await feeCategoryId();
      final id = await repo.createTransfer(
        amount: 500000,
        fromAccountId: origin,
        toAccountId: dest,
        date: DateTime(2026, 6, 1),
        gmf: 2000,
        fee: 6301,
        feeCategoryId: catId,
      );
      await repo.deleteTransaction(id);
      expect(await balanceOf(origin), 1000000); // todo revertido
      expect(await balanceOf(dest), 0);
      expect(await db.select(db.transactions).get(), isEmpty);
    });

    test('monthlyDebitsFromAccount suma débitos del mes, sin los costos ligados',
        () async {
      final origin = await makeBank(balance: 2000000);
      final dest = await makeBank(balance: 0);
      final catId = await feeCategoryId();
      await repo.createTransaction(
        type: TransactionType.expense,
        amount: 100000,
        accountId: origin,
        date: DateTime(2026, 6, 2),
      );
      await repo.createTransfer(
        amount: 300000,
        fromAccountId: origin,
        toAccountId: dest,
        date: DateTime(2026, 6, 3),
        gmf: 1200,
        feeCategoryId: catId,
      );
      // 100.000 (gasto) + 300.000 (transfer). El 1.200 del 4×1000 NO cuenta.
      expect(await repo.monthlyDebitsFromAccount(origin, DateTime(2026, 6, 1)),
          400000);
      // Otro mes no cuenta.
      expect(await repo.monthlyDebitsFromAccount(origin, DateTime(2026, 7, 1)),
          0);
    });

    test('monthlyDebitsFromAccount excluye mismo-banco y pagos de tarjeta del cupo',
        () async {
      Future<int> bank(String code) => db.into(db.accounts).insert(
            AccountsCompanion.insert(
              name: code,
              type: AccountType.cuentaBancaria,
              institutionCode: Value(code),
              balance: const Value(9000000),
            ),
          );
      final origin = await bank('bancolombia');
      final sameBank = await bank('bancolombia');
      final otherBank = await bank('nequi');
      final card = await makeCard(debt: 50000); // deuda para recibir el pago

      await repo.createTransaction(
          type: TransactionType.expense,
          amount: 100000,
          accountId: origin,
          date: DateTime(2026, 6, 2));
      await repo.createTransfer(
          amount: 500000,
          fromAccountId: origin,
          toAccountId: sameBank, // mismo banco: exento, no consume cupo
          date: DateTime(2026, 6, 3));
      await repo.createTransfer(
          amount: 200000,
          fromAccountId: origin,
          toAccountId: otherBank, // otro banco: gravable, consume cupo
          date: DateTime(2026, 6, 4));
      await repo.createTransfer(
          amount: 50000,
          fromAccountId: origin,
          toCreditId: card, // pago de tarjeta: exento, no consume cupo
          date: DateTime(2026, 6, 5));

      // Solo gasto (100.000) + transfer a otro banco (200.000) = 300.000.
      expect(
        await repo.monthlyDebitsFromAccount(origin, DateTime(2026, 6, 1),
            sameInstitutionCode: 'bancolombia'),
        300000,
      );
    });
  });

  test('un ingreso/gasto debe tener exactamente un lado (cuenta o tarjeta)',
      () async {
    final cardId = await makeCard(debt: 0);
    // Ningún lado.
    expect(
      () => repo.createTransaction(
          type: TransactionType.expense,
          amount: 1000,
          date: DateTime(2026, 6, 1)),
      throwsArgumentError,
    );
    // Ambos lados.
    expect(
      () => repo.createTransaction(
          type: TransactionType.expense,
          amount: 1000,
          accountId: accountId,
          creditId: cardId,
          date: DateTime(2026, 6, 1)),
      throwsArgumentError,
    );
  });

  test('una transferencia necesita exactamente un destino (cuenta o tarjeta)',
      () async {
    final cardId = await makeCard(debt: 0);
    final otra = await db.into(db.accounts).insert(
          AccountsCompanion.insert(name: 'Nequi', type: AccountType.billetera),
        );
    // Sin destino.
    expect(
      () => repo.createTransfer(
          amount: 1000, fromAccountId: accountId, date: DateTime(2026, 6, 1)),
      throwsArgumentError,
    );
    // Dos destinos a la vez.
    expect(
      () => repo.createTransfer(
          amount: 1000,
          fromAccountId: accountId,
          toAccountId: otra,
          toCreditId: cardId,
          date: DateTime(2026, 6, 1)),
      throwsArgumentError,
    );
  });

  test('no se puede borrar una tarjeta con gastos (RESTRICT en credit_id)',
      () async {
    final cardId = await makeCard(debt: 0);
    await repo.createTransaction(
      type: TransactionType.expense,
      amount: 10000,
      creditId: cardId,
      date: DateTime(2026, 6, 1),
    );
    // El FK RESTRICT impide borrar la tarjeta referenciada por un gasto: se
    // archiva (isPaid), no se borra. (Con foreign_keys ON vía beforeOpen.)
    expect(
      () => (db.delete(db.credits)..where((c) => c.id.equals(cardId))).go(),
      throwsA(isA<Exception>()),
    );
  });

  test('rechaza un pago que excede la deuda de la tarjeta (sin capar)',
      () async {
    final cardId = await makeCard(debt: 50000);
    // Pagar 80.000 cuando se deben 50.000: se RECHAZA (capar perdería el sobrante
    // y rompería la reversibilidad al borrar/editar). Defensa en datos.
    expect(
      () => repo.createTransfer(
        amount: 80000,
        fromAccountId: accountId,
        toCreditId: cardId,
        date: DateTime(2026, 6, 1),
      ),
      throwsArgumentError,
    );
    // Rollback atómico: ni la deuda ni el saldo de la cuenta cambian.
    expect(await debtOf(cardId), 50000);
    expect(await balanceOf(accountId), 100000);
  });

  group('edición con efecto neto (auditoría final H1/M7/M14)', () {
    /// Deja una tarjeta con un gasto de 50k YA PAGADO (deuda viva $0).
    Future<({int cardId, int expenseId})> cardWithPaidExpense() async {
      final cardId = await makeCard(debt: 0);
      final expenseId = await repo.createTransaction(
        type: TransactionType.expense,
        amount: 50000,
        creditId: cardId,
        date: DateTime(2026, 6, 1),
      );
      await repo.createTransfer(
        amount: 50000,
        fromAccountId: accountId,
        toCreditId: cardId,
        date: DateTime(2026, 6, 5),
      );
      expect(await debtOf(cardId), 0);
      return (cardId: cardId, expenseId: expenseId);
    }

    test('editar solo la nota de un gasto con tarjeta ya pagada funciona',
        () async {
      final s = await cardWithPaidExpense();
      // Antes: la reversa intermedia dejaba la deuda en −50k y rechazaba
      // CUALQUIER edición, incluso de la nota, para siempre (H1).
      await repo.updateTransaction(
        id: s.expenseId,
        type: TransactionType.expense,
        amount: 50000,
        creditId: s.cardId,
        date: DateTime(2026, 6, 1),
        note: 'Mercado (corregido)',
      );
      expect(await debtOf(s.cardId), 0); // el estado final no cambió
      final tx = await (db.select(db.transactions)
            ..where((t) => t.id.equals(s.expenseId)))
          .getSingle();
      expect(tx.note, 'Mercado (corregido)');
    });

    test('subir el monto de un gasto con tarjeta pagada deja el neto en la deuda',
        () async {
      final s = await cardWithPaidExpense();
      await repo.updateTransaction(
        id: s.expenseId,
        type: TransactionType.expense,
        amount: 70000,
        creditId: s.cardId,
        date: DateTime(2026, 6, 1),
      );
      expect(await debtOf(s.cardId), 20000); // 0 − 50k + 70k
    });

    test('bajar el monto por debajo de lo ya pagado rechaza con causa tipada',
        () async {
      final s = await cardWithPaidExpense();
      // Estado final sería deuda −20k: se rechaza con la excepción tipada
      // (la UI muestra la causa real en vez de "inténtalo de nuevo").
      expect(
        () => repo.updateTransaction(
          id: s.expenseId,
          type: TransactionType.expense,
          amount: 30000,
          creditId: s.cardId,
          date: DateTime(2026, 6, 1),
        ),
        throwsA(isA<CreditOverpaymentException>()),
      );
      expect(await debtOf(s.cardId), 0); // rollback: nada cambió
    });

    test('borrar un gasto con tarjeta cuyo pago ya existe rechaza tipado',
        () async {
      final s = await cardWithPaidExpense();
      expect(
        () => repo.deleteTransaction(s.expenseId),
        throwsA(isA<CreditOverpaymentException>()),
      );
      expect(await debtOf(s.cardId), 0);
      expect(await balanceOf(accountId), 50000); // el pago sigue intacto
    });

    test('la última cuota de un plan salda la tarjeta con rotativo en \$0 (M7)',
        () async {
      final cardId = await makeCard(debt: 0);
      final planId = await db.into(db.installmentPurchases).insert(
            InstallmentPurchasesCompanion.insert(
              creditId: cardId,
              description: 'Nevera',
              principal: 1200000,
              installments: 12,
              purchaseDate: DateTime(2026, 1, 15),
              installmentsPaid: const Value(11),
            ),
          );
      // Con el plan activo, la tarjeta NO está saldada aunque el rotativo sea 0.
      expect((await creditOf(cardId)).isPaid, isFalse);

      final cuotaId = await repo.createTransaction(
        type: TransactionType.expense,
        amount: 100000, // última cuota (1.2M/12, MSI exacto)
        accountId: accountId,
        installmentPurchaseId: planId,
        date: DateTime(2026, 12, 15),
      );

      final plan = await (db.select(db.installmentPurchases)
            ..where((p) => p.id.equals(planId)))
          .getSingle();
      expect(plan.isSettled, isTrue);
      // Saldar el plan destrabó el saldado de la tarjeta (antes quedaba
      // atascada en activas para siempre: ningún pago volvía a evaluarla).
      expect((await creditOf(cardId)).isPaid, isTrue);

      // Y revertir la cuota REABRE la tarjeta (el espejo del mismo bug).
      await repo.deleteTransaction(cuotaId);
      final planAfter = await (db.select(db.installmentPurchases)
            ..where((p) => p.id.equals(planId)))
          .getSingle();
      expect(planAfter.isSettled, isFalse);
      expect((await creditOf(cardId)).isPaid, isFalse);
    });
  });

  test('borrar un avance de efectivo (transfer desde tarjeta) revierte ambos lados',
      () async {
    // Un avance de efectivo: la tarjeta presta y la cuenta recibe. La UI no lo
    // crea (el origen de una transferencia es siempre una cuenta); lo deja la
    // migración 2b al reasignar un transfer viejo con la tarjeta como origen.
    // Insertamos el estado ya aplicado (deuda +60k, cuenta +60k) y verificamos
    // que _applyMovement lo revierte al borrar.
    final cardId = await makeCard(debt: 160000); // 100k previa + 60k del avance
    await (db.update(db.accounts)..where((a) => a.id.equals(accountId)))
        .write(const AccountsCompanion(balance: Value(160000)));
    final avanceId = await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            type: TransactionType.transfer,
            amount: 60000,
            creditId: Value(cardId), // origen: la tarjeta (avance)
            toAccountId: Value(accountId), // destino: la cuenta
            date: DateTime(2026, 6, 1),
          ),
        );

    await repo.deleteTransaction(avanceId);
    expect(await debtOf(cardId), 100000); // revierte el avance (160k − 60k)
    expect(await balanceOf(accountId), 100000); // 160k − 60k
  });
}
