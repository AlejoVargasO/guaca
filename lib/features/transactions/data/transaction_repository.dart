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

  /// Los joins compartidos por todas las lecturas que devuelven
  /// [TransactionView]: categoría (puede faltar → left join) y cuenta.
  List<Join> get _joins => [
        leftOuterJoin(
          _db.categories,
          _db.categories.id.equalsExp(_db.transactions.categoryId),
        ),
        innerJoin(
          _db.accounts,
          _db.accounts.id.equalsExp(_db.transactions.accountId),
        ),
      ];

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
          _db.accounts.archived.equals(false))
      ..orderBy(_recentFirst);
    return query.watch().map(_mapRows);
  }

  /// Los últimos [limit] movimientos sin importar el mes, del más reciente al
  /// más antiguo. Alimenta el feed corto del Dashboard. Reactivo.
  Stream<List<TransactionView>> watchRecent({int limit = 5}) {
    final query = _db.select(_db.transactions).join(_joins)
      ..where(_db.accounts.archived.equals(false))
      ..orderBy(_recentFirst)
      ..limit(limit);
    return query.watch().map(_mapRows);
  }

  List<TransactionView> _mapRows(List<TypedResult> rows) => rows
      .map(
        (row) => TransactionView(
          transaction: row.readTable(_db.transactions),
          category: row.readTableOrNull(_db.categories),
          account: row.readTable(_db.accounts),
        ),
      )
      .toList();

  /// Crea un movimiento y ajusta el saldo de la cuenta, atómicamente.
  /// Devuelve el id del nuevo movimiento.
  Future<int> createTransaction({
    required TransactionType type,
    required int amount,
    required int accountId,
    int? categoryId,
    required DateTime date,
    String? note,
  }) {
    _requirePositive(amount);
    return _db.transaction(() async {
      final id = await _db.into(_db.transactions).insert(
            TransactionsCompanion.insert(
              type: type,
              amount: amount,
              accountId: accountId,
              categoryId: Value(categoryId),
              date: date,
              note: Value(note),
            ),
          );
      await _applyDelta(accountId, _delta(type, amount));
      return id;
    });
  }

  /// Edita un movimiento: revierte el efecto anterior (incluso si cambió de
  /// cuenta) y aplica el nuevo, todo atómico.
  Future<void> updateTransaction({
    required int id,
    required TransactionType type,
    required int amount,
    required int accountId,
    int? categoryId,
    required DateTime date,
    String? note,
  }) {
    _requirePositive(amount);
    return _db.transaction(() async {
      final old = await (_db.select(_db.transactions)
            ..where((t) => t.id.equals(id)))
          .getSingleOrNull();
      if (old == null) return;

      // Revierte el efecto anterior (puede haber sido en otra cuenta).
      await _applyDelta(old.accountId, -_delta(old.type, old.amount));

      await (_db.update(_db.transactions)..where((t) => t.id.equals(id))).write(
        TransactionsCompanion(
          type: Value(type),
          amount: Value(amount),
          accountId: Value(accountId),
          categoryId: Value(categoryId),
          date: Value(date),
          note: Value(note),
          updatedAt: Value(DateTime.now()),
        ),
      );

      // Aplica el efecto nuevo.
      await _applyDelta(accountId, _delta(type, amount));
    });
  }

  /// Borra un movimiento y revierte su efecto sobre el saldo, atómicamente.
  Future<void> deleteTransaction(int id) {
    return _db.transaction(() async {
      final tx = await (_db.select(_db.transactions)
            ..where((t) => t.id.equals(id)))
          .getSingleOrNull();
      if (tx == null) return;
      await (_db.delete(_db.transactions)..where((t) => t.id.equals(id))).go();
      await _applyDelta(tx.accountId, -_delta(tx.type, tx.amount));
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

  /// Cuánto cambia el saldo: +monto si es ingreso, −monto si es gasto.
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
