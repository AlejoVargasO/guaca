// `hide isNull`: drift y flutter_test exportan ambos `isNull`; aquí usamos el
// matcher de los tests (el repo no construye expresiones SQL en este archivo).
import 'package:drift/drift.dart' hide isNull;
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

  test('tarjeta de crédito: un gasto AUMENTA la deuda y un abono la baja (N1)',
      () async {
    // Tarjeta con deuda $100.000 (balance positivo = magnitud de la deuda).
    final cardId = await db.into(db.accounts).insert(
          AccountsCompanion.insert(
            name: 'Visa',
            type: AccountType.tarjetaCredito,
            balance: const Value(100000),
          ),
        );

    // Gastar $50.000 con la tarjeta AUMENTA la deuda: 100.000 → 150.000.
    final gastoId = await repo.createTransaction(
      type: TransactionType.expense,
      amount: 50000,
      accountId: cardId,
      date: DateTime(2026, 6, 1),
    );
    expect(await balanceOf(cardId), 150000);

    // Abonar $30.000 (ingreso) DISMINUYE la deuda: 150.000 → 120.000.
    await repo.createTransaction(
      type: TransactionType.income,
      amount: 30000,
      accountId: cardId,
      date: DateTime(2026, 6, 2),
    );
    expect(await balanceOf(cardId), 120000);

    // Borrar el gasto revierte su efecto: 120.000 → 70.000.
    await repo.deleteTransaction(gastoId);
    expect(await balanceOf(cardId), 70000);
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

  test('pagar la tarjeta por transferencia reduce su deuda (Banco → Tarjeta)',
      () async {
    final cardId = await db.into(db.accounts).insert(
          AccountsCompanion.insert(
            name: 'Visa',
            type: AccountType.tarjetaCredito,
            balance: const Value(200000), // deuda $200.000
          ),
        );

    // Transferir $80.000 del banco (accountId) a la tarjeta: el banco baja y la
    // DEUDA de la tarjeta baja (no sube), gracias a la inversión de signo.
    await repo.createTransfer(
      amount: 80000,
      fromAccountId: accountId,
      toAccountId: cardId,
      date: DateTime(2026, 6, 1),
    );
    expect(await balanceOf(accountId), 20000); // 100.000 − 80.000
    expect(await balanceOf(cardId), 120000); // 200.000 − 80.000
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
}
