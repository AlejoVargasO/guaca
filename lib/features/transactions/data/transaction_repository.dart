import 'package:drift/drift.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/transactions/data/transaction_view.dart';

/// Acceso a datos de los movimientos (ingresos y gastos).
///
/// Lo central aquí es que **crear, editar o borrar** un movimiento ajusta el
/// saldo de la cuenta afectada, y eso se hace **dentro de una transacción de
/// base de datos** (`_db.transaction`): si algo falla, no queda ni el
/// movimiento ni el saldo a medias. Esa es la garantía de integridad del dinero.
class TransactionRepository {
  final AppDatabase _db;

  TransactionRepository(this._db);

  /// Alias de la tabla de cuentas para el segundo join (la cuenta **destino** de
  /// una transferencia). Hay que aliasar porque unimos `accounts` dos veces en la
  /// misma consulta: una para el origen y otra para el destino.
  late final _toAccounts = _db.accounts.createAlias('to_account');

  /// Alias de `credits` para el join de la tarjeta **destino** de un pago de
  /// tarjeta (`toCreditId`), distinto del join de la tarjeta que **carga** un
  /// gasto (`creditId`, sobre la tabla base).
  late final _toCredits = _db.credits.createAlias('to_credit');

  /// Los joins compartidos por todas las lecturas que devuelven
  /// [TransactionView]: categoría, cuenta origen, cuenta destino y las dos
  /// tarjetas-lado (la que carga un gasto y la destino de un pago). TODOS son
  /// left join: tras la unificación N36/N37 un gasto con tarjeta no tiene cuenta
  /// (accountId NULL), así que la cuenta origen también puede faltar.
  List<Join> get _joins => [
        leftOuterJoin(
          _db.categories,
          _db.categories.id.equalsExp(_db.transactions.categoryId),
        ),
        leftOuterJoin(
          _db.accounts,
          _db.accounts.id.equalsExp(_db.transactions.accountId),
        ),
        leftOuterJoin(
          _toAccounts,
          _toAccounts.id.equalsExp(_db.transactions.toAccountId),
        ),
        leftOuterJoin(
          _db.credits,
          _db.credits.id.equalsExp(_db.transactions.creditId),
        ),
        leftOuterJoin(
          _toCredits,
          _toCredits.id.equalsExp(_db.transactions.toCreditId),
        ),
      ];

  /// Filtro de archivado tolerante al lado-tarjeta: un movimiento con tarjeta
  /// (accountId NULL) no se filtra por cuenta archivada (no tiene cuenta); el
  /// resto sí. Con left join, `accounts.archived` es NULL cuando no hay cuenta,
  /// y `= 0` sobre NULL daría NULL (excluiría el movimiento) sin el `isNull()`.
  Expression<bool> get _notArchived =>
      _db.transactions.accountId.isNull() | _db.accounts.archived.equals(false);

  /// El orden estándar: del movimiento más reciente al más antiguo. Se desempata
  /// por `id` para que dos movimientos del mismo día tengan un orden estable.
  List<OrderingTerm> get _recentFirst => [
        OrderingTerm.desc(_db.transactions.date),
        OrderingTerm.desc(_db.transactions.id),
      ];

  /// Movimientos de un mes (con su categoría y cuenta, vía join), del más
  /// reciente al más antiguo. Reactivo.
  Stream<List<TransactionView>> watchMonth(int year, int month) {
    final start = DateTime(year, month, 1);
    final end = DateTime(year, month + 1, 1);
    final query = _db.select(_db.transactions).join(_joins)
      ..where(_db.transactions.date.isBiggerOrEqualValue(start) &
          _db.transactions.date.isSmallerThanValue(end) &
          _notArchived)
      ..orderBy(_recentFirst);
    return query.watch().map(_mapRows);
  }

  /// Los últimos [limit] movimientos sin importar el mes, del más reciente al
  /// más antiguo. Alimenta el feed corto del Dashboard. Reactivo.
  Stream<List<TransactionView>> watchRecent({int limit = 5}) {
    final query = _db.select(_db.transactions).join(_joins)
      ..where(_notArchived)
      ..orderBy(_recentFirst)
      ..limit(limit);
    return query.watch().map(_mapRows);
  }

  List<TransactionView> _mapRows(List<TypedResult> rows) => rows
      .map(
        (row) => TransactionView(
          transaction: row.readTable(_db.transactions),
          category: row.readTableOrNull(_db.categories),
          account: row.readTableOrNull(_db.accounts),
          credit: row.readTableOrNull(_db.credits),
          toAccount: row.readTableOrNull(_toAccounts),
          toCredit: row.readTableOrNull(_toCredits),
        ),
      )
      .toList();

  /// Crea un movimiento (ingreso o gasto) y ajusta el saldo de la cuenta,
  /// atómicamente. Para transferencias entre cuentas, usa [createTransfer].
  /// Devuelve el id del nuevo movimiento.
  Future<int> createTransaction({
    required TransactionType type,
    required int amount,
    required int accountId,
    int? categoryId,
    required DateTime date,
    String? note,
    String? recipientName,
  }) {
    assert(type != TransactionType.transfer, 'Usa createTransfer para transferencias');
    _requirePositive(amount);
    return _db.transaction(() async {
      final id = await _db.into(_db.transactions).insert(
            TransactionsCompanion.insert(
              type: type,
              amount: amount,
              accountId: Value(accountId),
              categoryId: Value(categoryId),
              date: date,
              note: Value(note),
              recipientName: Value(recipientName),
            ),
          );
      await _applyMovement(1, type, amount, accountId, null);
      return id;
    });
  }

  /// Crea una **transferencia**: mueve [amount] de [fromAccountId] (origen) a
  /// [toAccountId] (destino), atómicamente y sin contar como ingreso/gasto. Para
  /// pagar una tarjeta de crédito, el destino es la tarjeta: `_applyDelta` ya
  /// invierte el signo en tarjetas, así que la deuda BAJA. Devuelve el id.
  Future<int> createTransfer({
    required int amount,
    required int fromAccountId,
    required int toAccountId,
    required DateTime date,
    String? note,
  }) {
    _requirePositive(amount);
    _requireDistinct(fromAccountId, toAccountId);
    return _db.transaction(() async {
      final id = await _db.into(_db.transactions).insert(
            TransactionsCompanion.insert(
              type: TransactionType.transfer,
              amount: amount,
              accountId: Value(fromAccountId),
              toAccountId: Value(toAccountId),
              date: date,
              note: Value(note),
            ),
          );
      await _applyMovement(
          1, TransactionType.transfer, amount, fromAccountId, toAccountId);
      return id;
    });
  }

  /// Edita un movimiento: revierte el efecto anterior (con su tipo y cuentas
  /// viejas, incluso si era transferencia o cambió de cuenta) y aplica el nuevo,
  /// todo atómico. Pasa [toAccountId] (no nulo) para convertirlo en/mantenerlo
  /// como transferencia; déjalo nulo para ingreso/gasto.
  Future<void> updateTransaction({
    required int id,
    required TransactionType type,
    required int amount,
    required int accountId,
    int? toAccountId,
    int? categoryId,
    required DateTime date,
    String? note,
    String? recipientName,
  }) {
    _requirePositive(amount);
    if (type == TransactionType.transfer) {
      _requireDistinct(accountId, toAccountId);
    }
    return _db.transaction(() async {
      final old = await (_db.select(_db.transactions)
            ..where((t) => t.id.equals(id)))
          .getSingleOrNull();
      if (old == null) return;

      // Revierte el efecto anterior (su tipo viejo decide si afectó una o dos
      // cuentas; podía ser una transferencia entre cuentas distintas).
      // `accountId!`: en esta etapa (esquema + migración de N36/N37) todo
      // movimiento aún tiene cuenta; la rama del lado-tarjeta (creditId) en
      // _applyMovement llega en el sub-paso 3, que quitará el unwrap.
      await _applyMovement(
          -1, old.type, old.amount, old.accountId!, old.toAccountId);

      await (_db.update(_db.transactions)..where((t) => t.id.equals(id))).write(
        TransactionsCompanion(
          type: Value(type),
          amount: Value(amount),
          accountId: Value(accountId),
          // Value(null) limpia el destino al pasar de transferencia a ingreso/gasto.
          toAccountId: Value(toAccountId),
          categoryId: Value(categoryId),
          date: Value(date),
          note: Value(note),
          recipientName: Value(recipientName),
          updatedAt: Value(DateTime.now()),
        ),
      );

      // Aplica el efecto nuevo.
      await _applyMovement(1, type, amount, accountId, toAccountId);
    });
  }

  /// Borra un movimiento y revierte su efecto sobre el/los saldo(s), atómicamente
  /// (una transferencia devuelve el dinero a ambas cuentas).
  Future<void> deleteTransaction(int id) {
    return _db.transaction(() async {
      final tx = await (_db.select(_db.transactions)
            ..where((t) => t.id.equals(id)))
          .getSingleOrNull();
      if (tx == null) return;
      await (_db.delete(_db.transactions)..where((t) => t.id.equals(id))).go();
      // `accountId!`: ver nota en updateTransaction (lado-tarjeta llega en el
      // sub-paso 3 de N36/N37).
      await _applyMovement(-1, tx.type, tx.amount, tx.accountId!, tx.toAccountId);
    });
  }

  /// El monto de un movimiento es SIEMPRE positivo (el signo lo da el tipo).
  /// Defensa en la capa de datos: aunque hoy el formulario lo valida, cualquier
  /// otro llamador (import, sync futuro, tests) no debe poder insertar <= 0.
  void _requirePositive(int amount) {
    if (amount <= 0) {
      throw ArgumentError.value(amount, 'amount', 'El monto debe ser positivo');
    }
  }

  /// Una transferencia tiene que ir entre cuentas DISTINTAS (y con destino).
  /// Si no, "movería" dinero a sí misma: el saldo no cambiaría pero ensuciaría
  /// el historial. Defensa en datos, además de la validación del formulario.
  void _requireDistinct(int fromAccountId, int? toAccountId) {
    if (toAccountId == null || fromAccountId == toAccountId) {
      throw ArgumentError.value(toAccountId, 'toAccountId',
          'El origen y el destino deben ser cuentas distintas');
    }
  }

  /// Aplica (sign = 1) o revierte (sign = −1) el efecto de un movimiento sobre
  /// el/los saldo(s), dentro de la transacción de BD que ya abrió quien llama.
  ///
  /// - Ingreso/gasto: una sola cuenta, con el signo de [_delta].
  /// - Transferencia: el **origen** pierde [amount] y el **destino** recibe
  ///   [amount]. `_applyDelta` invierte el signo en tarjetas, así que pagar una
  ///   tarjeta (destino = tarjeta) reduce su deuda sin lógica extra aquí.
  Future<void> _applyMovement(
    int sign,
    TransactionType type,
    int amount,
    int accountId,
    int? toAccountId,
  ) async {
    if (type == TransactionType.transfer) {
      await _applyDelta(accountId, -amount * sign);
      if (toAccountId != null) {
        await _applyDelta(toAccountId, amount * sign);
      }
    } else {
      await _applyDelta(accountId, _delta(type, amount) * sign);
    }
  }

  /// Cuánto cambia el saldo de la cuenta afectada: +monto si es ingreso, −monto
  /// si es gasto (las transferencias no pasan por aquí; ver [_applyMovement]).
  int _delta(TransactionType type, int amount) =>
      type == TransactionType.income ? amount : -amount;

  /// Aplica un cambio al saldo de una cuenta (lectura-modificación-escritura,
  /// segura porque SIEMPRE se llama dentro de `_db.transaction()`).
  ///
  /// **Tarjeta de crédito:** su `balance` es la DEUDA como magnitud positiva
  /// (`signedBalance` la niega solo para mostrarla). Por eso el efecto de un
  /// movimiento va AL REVÉS que en un activo: un **gasto** (cargar la tarjeta)
  /// AUMENTA la deuda y un **ingreso** (abonar) la DISMINUYE. Sin esta inversión,
  /// comprar con la tarjeta "pagaba" la deuda y un sobregiro la convertía en
  /// activo que sumaba al patrimonio (hallazgo N1).
  Future<void> _applyDelta(int accountId, int delta) async {
    final account = await (_db.select(_db.accounts)
          ..where((a) => a.id.equals(accountId)))
        .getSingle();
    final effective =
        account.type == AccountType.tarjetaCredito ? -delta : delta;
    await (_db.update(_db.accounts)..where((a) => a.id.equals(accountId))).write(
      AccountsCompanion(
        balance: Value(account.balance + effective),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }
}
