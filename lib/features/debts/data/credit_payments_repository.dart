import 'package:drift/drift.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';

/// Un pago recibido por un crédito, listo para la pantalla "Ver pagos": el
/// movimiento (la verdad del dinero), su desglose capital/interés si existe
/// (los pagos anteriores a la v17 no tienen — se muestran "sin desglose") y la
/// cuenta de origen (null si se borró; el movimiento la conserva como historia
/// solo mientras exista la cuenta).
class CreditPaymentView {
  final Transaction transaction;
  final CreditPayment? split;
  final Account? fromAccount;

  const CreditPaymentView({
    required this.transaction,
    required this.split,
    required this.fromAccount,
  });
}

/// Lecturas de los pagos a créditos y su desglose (Oleada 2, slice 4). La
/// ESCRITURA del desglose no vive aquí: la hace TransactionRepository dentro
/// de la misma transacción de BD que mueve el dinero del pago.
class CreditPaymentsRepository {
  final AppDatabase _db;

  CreditPaymentsRepository(this._db);

  /// Los pagos recibidos por el crédito [creditId] (transfers → `toCreditId`),
  /// del más reciente al más antiguo, con su desglose y cuenta de origen.
  /// Incluye pagos desde cuentas archivadas (son historia, no se ocultan).
  /// Reactivo.
  Stream<List<CreditPaymentView>> watchPaymentsFor(int creditId) {
    final query =
        _db.select(_db.transactions).join([
            leftOuterJoin(
              _db.creditPayments,
              _db.creditPayments.transactionId.equalsExp(_db.transactions.id),
            ),
            leftOuterJoin(
              _db.accounts,
              _db.accounts.id.equalsExp(_db.transactions.accountId),
            ),
          ])
          // El filtro exige type=transfer además del destino: un no-transfer con
          // toCreditId residual (imposible desde la UI, pero el repo no lo forzaba
          // históricamente) no debe colarse como pago fantasma (review Slice 4).
          ..where(
            _db.transactions.toCreditId.equals(creditId) &
                _db.transactions.type.equalsValue(TransactionType.transfer),
          )
          ..orderBy([
            OrderingTerm.desc(_db.transactions.date),
            OrderingTerm.desc(_db.transactions.id),
          ]);
    return query.watch().map(
      (rows) => [
        for (final row in rows)
          CreditPaymentView(
            transaction: row.readTable(_db.transactions),
            split: row.readTableOrNull(_db.creditPayments),
            fromAccount: row.readTableOrNull(_db.accounts),
          ),
      ],
    );
  }
}
