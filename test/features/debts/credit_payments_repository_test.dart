// `hide isNull, isNotNull`: drift y flutter_test exportan ambos; aquí usamos
// los matchers de los tests.
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/core/finance/rate_conversion.dart';
import 'package:guaca/features/debts/data/credit_payments_repository.dart';
import 'package:guaca/features/transactions/data/transaction_repository.dart';

void main() {
  late AppDatabase db;
  late TransactionRepository repo;
  late CreditPaymentsRepository payments;
  late int accountId;

  setUp(() async {
    db = AppDatabase(NativeDatabase.memory());
    repo = TransactionRepository(db);
    payments = CreditPaymentsRepository(db);
    accountId = await db.into(db.accounts).insert(
          AccountsCompanion.insert(
            name: 'Bancolombia',
            type: AccountType.cuentaBancaria,
            balance: const Value(1000000),
          ),
        );
  });

  tearDown(() => db.close());

  /// Crea una tarjeta con [debt] de deuda y 28% E.A.
  Future<int> makeCard({required int debt, double tasaEa = 0.28}) =>
      db.into(db.credits).insert(
            CreditsCompanion.insert(
              type: CreditType.creditCard,
              name: 'Visa',
              currentBalance: debt,
              tasaEa: tasaEa,
            ),
          );

  Future<List<CreditPayment>> splitRows() =>
      db.select(db.creditPayments).get();

  test('un pago de tarjeta fotografía su desglose sobre el saldo previo',
      () async {
    final cardId = await makeCard(debt: 500000);
    final txId = await repo.createTransfer(
      amount: 200000,
      fromAccountId: accountId,
      toCreditId: cardId,
      date: DateTime(2026, 6, 15),
    );

    final rows = await splitRows();
    expect(rows.length, 1);
    final row = rows.single;
    expect(row.creditId, cardId);
    expect(row.transactionId, txId);
    expect(row.amount, 200000);
    expect(row.balanceBefore, 500000); // el saldo ANTES de aplicar el pago
    expect(row.interestPortion, (500000 * eaToMonthly(0.28)).round());
    expect(row.paidAt, DateTime(2026, 6, 15));

    // El dinero no cambió de mecánica: la deuda bajó por el monto COMPLETO.
    final credit = await (db.select(db.credits)
          ..where((c) => c.id.equals(cardId)))
        .getSingle();
    expect(credit.currentBalance, 300000);
  });

  test('una transferencia entre cuentas NO crea desglose', () async {
    final otherId = await db.into(db.accounts).insert(
          AccountsCompanion.insert(name: 'Nequi', type: AccountType.billetera),
        );
    await repo.createTransfer(
      amount: 100000,
      fromAccountId: accountId,
      toAccountId: otherId,
      date: DateTime(2026, 6, 1),
    );
    expect(await splitRows(), isEmpty);
  });

  test('editar solo la nota conserva la foto histórica intacta '
      '(aunque haya historia posterior)', () async {
    final cardId = await makeCard(debt: 500000);
    final txId = await repo.createTransfer(
      amount: 100000,
      fromAccountId: accountId,
      toCreditId: cardId,
      date: DateTime(2026, 6, 15),
    );
    final original = (await splitRows()).single;
    // Historia POSTERIOR al pago: una compra sube la deuda a 700000. Antes del
    // arreglo del review, editar la nota re-fotografiaba con el saldo de hoy
    // (revertido = 800000) y corrompía el histórico.
    await repo.createTransaction(
      type: TransactionType.expense,
      amount: 300000,
      creditId: cardId,
      date: DateTime(2026, 6, 20),
    );

    await repo.updateTransaction(
      id: txId,
      type: TransactionType.transfer,
      amount: 100000, // sin cambio
      accountId: accountId,
      toCreditId: cardId,
      date: DateTime(2026, 6, 15),
      note: 'typo corregido',
    );

    final row = (await splitRows()).single;
    expect(row.balanceBefore, 500000); // la foto histórica NO se reescribió
    expect(row.interestPortion, original.interestPortion);
    expect(row.amount, 100000);
  });

  test('editar el monto re-parte sobre el balanceBefore GUARDADO, '
      'no sobre el saldo vivo', () async {
    final cardId = await makeCard(debt: 500000);
    final txId = await repo.createTransfer(
      amount: 100000,
      fromAccountId: accountId,
      toCreditId: cardId,
      date: DateTime(2026, 6, 15),
    );
    // Historia posterior que mueve el saldo vivo (700000; revertido sería
    // 800000): NO debe contaminar la base del re-parto.
    await repo.createTransaction(
      type: TransactionType.expense,
      amount: 300000,
      creditId: cardId,
      date: DateTime(2026, 6, 20),
    );

    await repo.updateTransaction(
      id: txId,
      type: TransactionType.transfer,
      amount: 250000,
      accountId: accountId,
      toCreditId: cardId,
      date: DateTime(2026, 6, 16),
    );

    final rows = await splitRows();
    expect(rows.length, 1); // se actualizó, no se acumuló
    final row = rows.single;
    expect(row.amount, 250000);
    expect(row.balanceBefore, 500000); // la base histórica guardada
    expect(row.interestPortion, (500000 * eaToMonthly(0.28)).round());
    expect(row.paidAt, DateTime(2026, 6, 16));
  });

  test('editar un pago pre-v17 (sin foto) no le inventa desglose', () async {
    final cardId = await makeCard(debt: 500000);
    // Pago "viejo": movimiento crudo sin fila de desglose.
    final txId = await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            type: TransactionType.transfer,
            amount: 70000,
            accountId: Value(accountId),
            toCreditId: Value(cardId),
            date: DateTime(2026, 5, 1),
          ),
        );

    await repo.updateTransaction(
      id: txId,
      type: TransactionType.transfer,
      amount: 70000,
      accountId: accountId,
      toCreditId: cardId,
      date: DateTime(2026, 5, 1),
      note: 'nota nueva',
    );

    // Sigue "sin desglose": inventarlo con el saldo de hoy sería justo la
    // reconstrucción que el modelo rechaza (sin backfill).
    expect(await splitRows(), isEmpty);
  });

  test('un ingreso/gasto no puede llevar destino (toCreditId residual)',
      () async {
    final cardId = await makeCard(debt: 500000);
    final txId = await repo.createTransaction(
      type: TransactionType.expense,
      amount: 30000,
      accountId: accountId,
      date: DateTime(2026, 6, 1),
    );
    // El guard valida ANTES de abrir la transacción de BD (lanza síncrono).
    expect(
      () => repo.updateTransaction(
        id: txId,
        type: TransactionType.expense,
        amount: 30000,
        accountId: accountId,
        toCreditId: cardId, // residual: un gasto no tiene destino
        date: DateTime(2026, 6, 1),
      ),
      throwsArgumentError,
    );
  });

  test('watchPaymentsFor ignora un no-transfer con toCreditId residual',
      () async {
    final cardId = await makeCard(debt: 500000);
    // Fila corrupta insertada por fuera del repo (el guard nuevo lo impide por
    // las vías normales): un expense con toCreditId no es un pago.
    await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            type: TransactionType.expense,
            amount: 50000,
            accountId: Value(accountId),
            toCreditId: Value(cardId),
            date: DateTime(2026, 6, 1),
          ),
        );
    expect(await payments.watchPaymentsFor(cardId).first, isEmpty);
  });

  test('editar un pago a transferencia entre cuentas borra el desglose',
      () async {
    final cardId = await makeCard(debt: 500000);
    final otherId = await db.into(db.accounts).insert(
          AccountsCompanion.insert(name: 'Nequi', type: AccountType.billetera),
        );
    final txId = await repo.createTransfer(
      amount: 100000,
      fromAccountId: accountId,
      toCreditId: cardId,
      date: DateTime(2026, 6, 15),
    );
    expect((await splitRows()).length, 1);

    await repo.updateTransaction(
      id: txId,
      type: TransactionType.transfer,
      amount: 100000,
      accountId: accountId,
      toAccountId: otherId,
      date: DateTime(2026, 6, 15),
    );
    expect(await splitRows(), isEmpty);
  });

  test('editar una transferencia entre cuentas a pago crea el desglose',
      () async {
    final cardId = await makeCard(debt: 400000);
    final otherId = await db.into(db.accounts).insert(
          AccountsCompanion.insert(name: 'Nequi', type: AccountType.billetera),
        );
    final txId = await repo.createTransfer(
      amount: 150000,
      fromAccountId: accountId,
      toAccountId: otherId,
      date: DateTime(2026, 6, 10),
    );
    expect(await splitRows(), isEmpty);

    await repo.updateTransaction(
      id: txId,
      type: TransactionType.transfer,
      amount: 150000,
      accountId: accountId,
      toCreditId: cardId,
      date: DateTime(2026, 6, 10),
    );
    final row = (await splitRows()).single;
    expect(row.creditId, cardId);
    expect(row.balanceBefore, 400000);
  });

  test('borrar el pago borra su desglose (cascade del FK)', () async {
    final cardId = await makeCard(debt: 500000);
    final txId = await repo.createTransfer(
      amount: 100000,
      fromAccountId: accountId,
      toCreditId: cardId,
      date: DateTime(2026, 6, 15),
    );
    expect((await splitRows()).length, 1);

    await repo.deleteTransaction(txId);
    expect(await splitRows(), isEmpty);
    // Y la reversa del dinero siguió intacta.
    final credit = await (db.select(db.credits)
          ..where((c) => c.id.equals(cardId)))
        .getSingle();
    expect(credit.currentBalance, 500000);
  });

  test('un pago mayor que la deuda hace rollback total: ni pago ni desglose',
      () async {
    final cardId = await makeCard(debt: 50000);
    await expectLater(
      repo.createTransfer(
        amount: 80000,
        fromAccountId: accountId,
        toCreditId: cardId,
        date: DateTime(2026, 6, 15),
      ),
      throwsArgumentError,
    );
    expect(await splitRows(), isEmpty); // la foto se fue con el rollback
    expect(await db.select(db.transactions).get(), isEmpty);
  });

  test('un pago a un préstamo también se desglosa (interés de la cuota)',
      () async {
    final loanId = await db.into(db.credits).insert(
          CreditsCompanion.insert(
            type: CreditType.loan,
            name: 'Crédito de carro',
            currentBalance: 10000000,
            tasaEa: 0.18,
          ),
        );
    await repo.createTransfer(
      amount: 500000,
      fromAccountId: accountId,
      toCreditId: loanId,
      date: DateTime(2026, 6, 15),
    );
    final row = (await splitRows()).single;
    expect(row.interestPortion, (10000000 * eaToMonthly(0.18)).round());
  });

  test('watchPaymentsFor: desglose, origen, y los pagos viejos sin desglose',
      () async {
    final cardId = await makeCard(debt: 500000);
    // Un pago "viejo" (anterior a la v17): el movimiento existe pero no tiene
    // fila de desglose (se inserta crudo, sin pasar por el repo).
    await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            type: TransactionType.transfer,
            amount: 70000,
            accountId: Value(accountId),
            toCreditId: Value(cardId),
            date: DateTime(2026, 5, 1),
          ),
        );
    // Un pago nuevo, por el repo (con desglose).
    await repo.createTransfer(
      amount: 100000,
      fromAccountId: accountId,
      toCreditId: cardId,
      date: DateTime(2026, 6, 15),
    );

    final views = await payments.watchPaymentsFor(cardId).first;
    expect(views.length, 2);
    // Más reciente primero.
    expect(views[0].transaction.amount, 100000);
    expect(views[0].split, isNotNull);
    expect(views[0].split!.balanceBefore, 500000);
    expect(views[0].fromAccount?.name, 'Bancolombia');
    // El viejo aparece, sin desglose.
    expect(views[1].transaction.amount, 70000);
    expect(views[1].split, isNull);
    expect(views[1].fromAccount?.name, 'Bancolombia');
  });

  test('watchPaymentsFor solo trae los pagos DEL crédito pedido', () async {
    final cardA = await makeCard(debt: 500000);
    final cardB = await db.into(db.credits).insert(
          CreditsCompanion.insert(
            type: CreditType.creditCard,
            name: 'Mastercard',
            currentBalance: 300000,
            tasaEa: 0.28,
          ),
        );
    await repo.createTransfer(
      amount: 100000,
      fromAccountId: accountId,
      toCreditId: cardA,
      date: DateTime(2026, 6, 15),
    );
    await repo.createTransfer(
      amount: 50000,
      fromAccountId: accountId,
      toCreditId: cardB,
      date: DateTime(2026, 6, 16),
    );
    final views = await payments.watchPaymentsFor(cardA).first;
    expect(views.length, 1);
    expect(views.single.transaction.amount, 100000);
  });
}
