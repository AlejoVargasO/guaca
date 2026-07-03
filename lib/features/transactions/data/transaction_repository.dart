import 'package:drift/drift.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/debts/domain/installment_plan.dart';
import 'package:guaca/features/debts/domain/payment_split.dart';
import 'package:guaca/features/transactions/data/transaction_view.dart';

/// La operación dejaría la deuda de una tarjeta por debajo de $0 (pagar más de
/// lo que se debe, o quitar un gasto cuya deuda ya se pagó). Extiende
/// [ArgumentError] (sigue siendo el rechazo de defensa en datos de siempre)
/// pero con tipo propio para que la UI explique la causa real en vez del
/// "inténtalo de nuevo" genérico — reintentar jamás funcionará (auditoría
/// final H1/M14).
class CreditOverpaymentException extends ArgumentError {
  /// Nombre de la tarjeta/crédito afectado.
  final String creditName;

  /// Deuda viva (en pesos) en el momento del rechazo.
  final int currentDebt;

  CreditOverpaymentException(this.creditName, this.currentDebt)
      : super('La operación dejaría la deuda de "$creditName" por debajo de 0 '
            '(deuda actual: $currentDebt)');
}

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

  /// Crea un movimiento de ingreso o gasto y ajusta el saldo del lado afectado,
  /// atómicamente. El lado es una **cuenta** ([accountId]) o una **tarjeta**
  /// ([creditId]) — exactamente uno —: un gasto con tarjeta SUBE su deuda. Para
  /// transferencias entre cuentas o pagos de tarjeta, usa [createTransfer].
  /// Devuelve el id del nuevo movimiento.
  Future<int> createTransaction({
    required TransactionType type,
    required int amount,
    int? accountId,
    int? creditId,
    int? categoryId,
    required DateTime date,
    String? note,
    String? recipientName,
    String? medio,
    int? installmentPurchaseId,
  }) {
    assert(type != TransactionType.transfer, 'Usa createTransfer para transferencias');
    _requirePositive(amount);
    _requireExactlyOneSide(accountId, creditId);
    _requireInstallmentShape(type, accountId, creditId, installmentPurchaseId);
    return _db.transaction(() async {
      final id = await _db.into(_db.transactions).insert(
            TransactionsCompanion.insert(
              type: type,
              amount: amount,
              accountId: Value(accountId),
              creditId: Value(creditId),
              categoryId: Value(categoryId),
              date: date,
              note: Value(note),
              recipientName: Value(recipientName),
              medio: Value(medio),
              installmentPurchaseId: Value(installmentPurchaseId),
            ),
          );
      await _applyMovement(
          1, type, amount, accountId, null, creditId, null, installmentPurchaseId);
      return id;
    });
  }

  /// Crea una **transferencia**: mueve [amount] desde [fromAccountId] (origen,
  /// siempre una cuenta) hacia otra **cuenta** ([toAccountId]) o hacia una
  /// **tarjeta** ([toCreditId], un pago que BAJA su deuda) — exactamente uno de
  /// los dos destinos —, atómicamente y sin contar como ingreso/gasto. Devuelve
  /// el id.
  Future<int> createTransfer({
    required int amount,
    required int fromAccountId,
    int? toAccountId,
    int? toCreditId,
    required DateTime date,
    String? note,
    String? medio,
    int fee = 0, // comisión (p. ej. cajero), micro-gasto ligado
    int gmf = 0, // 4×1000, micro-gasto ligado
    int? feeCategoryId, // "Comisiones y cargos" (lo resuelve quien llama)
  }) {
    _requirePositive(amount);
    _requireTransferDestination(fromAccountId, toAccountId, toCreditId);
    if (fee < 0 || gmf < 0) {
      throw ArgumentError('La comisión y el 4×1000 no pueden ser negativos');
    }
    return _db.transaction(() async {
      final id = await _db.into(_db.transactions).insert(
            TransactionsCompanion.insert(
              type: TransactionType.transfer,
              amount: amount,
              accountId: Value(fromAccountId),
              toAccountId: Value(toAccountId),
              toCreditId: Value(toCreditId),
              date: date,
              note: Value(note),
              medio: Value(medio),
            ),
          );
      // El desglose capital/interés se fotografía ANTES de aplicar el pago (el
      // saldo previo del crédito es la base del estimado). Va dentro de la misma
      // transacción de BD: si el pago falla (p. ej. paga más que la deuda), el
      // rollback también se lleva la foto.
      if (toCreditId != null) {
        await _recordPaymentSplit(
            transactionId: id,
            creditId: toCreditId,
            amount: amount,
            date: date);
      }
      await _applyMovement(1, TransactionType.transfer, amount, fromAccountId,
          toAccountId, null, toCreditId, null);
      // El 4×1000 y la comisión se registran como GASTOS ligados desde el origen
      // (cuentan en reportes/cubos como "Comisiones y cargos"). Una sola vía de
      // descuento: cada micro-gasto mueve su dinero con _applyMovement; no se suma
      // además un _applyDelta de la comisión (evita el doble descuento).
      if (gmf > 0) {
        await _createLinkedCost(
            parentId: id,
            accountId: fromAccountId,
            amount: gmf,
            note: '4×1000',
            categoryId: feeCategoryId,
            date: date);
      }
      if (fee > 0) {
        await _createLinkedCost(
            parentId: id,
            accountId: fromAccountId,
            amount: fee,
            note: 'Comisión',
            categoryId: feeCategoryId,
            date: date);
      }
      return id;
    });
  }

  /// Inserta un **costo ligado** (4×1000 / comisión) como gasto desde la cuenta
  /// origen, apuntando a su transferencia padre, y aplica su efecto. Va dentro de
  /// la `_db.transaction` que ya abrió quien llama.
  Future<void> _createLinkedCost({
    required int parentId,
    required int accountId,
    required int amount,
    required String note,
    int? categoryId,
    required DateTime date,
  }) async {
    await _db.into(_db.transactions).insert(
          TransactionsCompanion.insert(
            type: TransactionType.expense,
            amount: amount,
            accountId: Value(accountId),
            categoryId: Value(categoryId),
            date: date,
            note: Value(note),
            linkedTransactionId: Value(parentId),
          ),
        );
    await _applyMovement(
        1, TransactionType.expense, amount, accountId, null, null, null, null);
  }

  /// Suma de los **débitos gravables** de [accountId] en el mes de [month] (los
  /// que consumen el tope de exención del 4×1000 de una cuenta marcada): gastos +
  /// transferencias de salida, EXCLUYENDO los que NO pagarían 4×1000 igual —los
  /// costos ligados (4×1000/comisión), los **pagos de tarjeta** (`toCreditId`) y
  /// las transferencias al **mismo banco** ([sameInstitutionCode]==destino)—,
  /// porque esas operaciones exentas no deben gastar el cupo de 350 UVT.
  Future<int> monthlyDebitsFromAccount(int accountId, DateTime month,
      {String? sameInstitutionCode}) async {
    final start = DateTime(month.year, month.month, 1);
    final end = DateTime(month.year, month.month + 1, 1);
    final toAcc = _db.accounts.createAlias('mdfa_to');
    final rows = await (_db.select(_db.transactions).join([
      leftOuterJoin(toAcc, toAcc.id.equalsExp(_db.transactions.toAccountId)),
    ])
          ..where(_db.transactions.accountId.equals(accountId) &
              (_db.transactions.type.equalsValue(TransactionType.expense) |
                  _db.transactions.type.equalsValue(TransactionType.transfer)) &
              _db.transactions.linkedTransactionId.isNull() &
              _db.transactions.toCreditId.isNull() & // pago de tarjeta: exento
              _db.transactions.date.isBiggerOrEqualValue(start) &
              _db.transactions.date.isSmallerThanValue(end)))
        .get();
    var sum = 0;
    for (final r in rows) {
      final destInst = r.readTableOrNull(toAcc)?.institutionCode;
      // Transferencia al mismo banco: exenta, no consume el cupo.
      if (sameInstitutionCode != null && destInst == sameInstitutionCode) {
        continue;
      }
      sum += r.readTable(_db.transactions).amount;
    }
    return sum;
  }

  /// Los **costos ligados** (4×1000/comisión) de la transferencia [parentId].
  Future<List<Transaction>> linkedCostsFor(int parentId) {
    return (_db.select(_db.transactions)
          ..where((t) => t.linkedTransactionId.equals(parentId)))
        .get();
  }

  /// Edita un movimiento: revierte el efecto anterior (con su tipo y lados viejos,
  /// sea gasto/ingreso desde cuenta o tarjeta, transferencia o pago de tarjeta) y
  /// aplica el nuevo, todo atómico. El lado nuevo es una cuenta o una tarjeta;
  /// para una transferencia/pago, pasa el destino correspondiente ([toAccountId]
  /// o [toCreditId]); para un ingreso/gasto, déjalos nulos.
  Future<void> updateTransaction({
    required int id,
    required TransactionType type,
    required int amount,
    int? accountId,
    int? creditId,
    int? toAccountId,
    int? toCreditId,
    int? categoryId,
    required DateTime date,
    String? note,
    String? recipientName,
    String? medio,
    int? installmentPurchaseId,
  }) {
    _requirePositive(amount);
    if (type == TransactionType.transfer) {
      _requireTransferDestination(accountId, toAccountId, toCreditId);
    } else {
      _requireExactlyOneSide(accountId, creditId);
      // Un ingreso/gasto no lleva destino: un `toCreditId` residual en un
      // expense se colaría en "Ver pagos" como pago fantasma (defensa en
      // datos, simétrica a _requireTransferDestination — review Slice 4).
      if (toAccountId != null || toCreditId != null) {
        throw ArgumentError(
            'Un ingreso/gasto no lleva destino (toAccountId/toCreditId son '
            'de transferencias)');
      }
    }
    _requireInstallmentShape(type, accountId, creditId, installmentPurchaseId);
    return _db.transaction(() async {
      final old = await (_db.select(_db.transactions)
            ..where((t) => t.id.equals(id)))
          .getSingleOrNull();
      if (old == null) return;

      // El efecto de la edición se aplica como delta NETO por entidad (forma
      // vieja revertida + forma nueva), validando el invariante (deuda >= 0)
      // solo sobre el ESTADO FINAL. Revertir y re-aplicar como dos pasos
      // rechazaba ediciones perfectamente legales: cambiar solo la nota de un
      // gasto con tarjeta ya pagada "bajaba" la deuda por debajo de 0 en el
      // paso intermedio y bloqueaba el movimiento para siempre (auditoría
      // final H1). Los deltas se aplican al final, tras decidir la foto.
      final accountDeltas = <int, int>{};
      final creditDeltas = <int, int>{};
      _accumulateMovement(accountDeltas, creditDeltas, -1, old.type,
          old.amount, old.accountId, old.toAccountId, old.creditId,
          old.toCreditId);
      _accumulateMovement(accountDeltas, creditDeltas, 1, type, amount,
          accountId, toAccountId, creditId, toCreditId);

      // La foto del desglose (si el movimiento era un pago) se decide ABAJO,
      // después de escribir la forma nueva: la regla es NO recalcular una foto
      // histórica con el saldo vivo (depende de la historia posterior al pago;
      // re-fotografiarla al editar la nota corrompería el histórico — HIGH del
      // review del Slice 4).
      final oldSplit = await (_db.select(_db.creditPayments)
            ..where((p) => p.transactionId.equals(id)))
          .getSingleOrNull();

      await (_db.update(_db.transactions)..where((t) => t.id.equals(id))).write(
        TransactionsCompanion(
          type: Value(type),
          amount: Value(amount),
          // Value(null) limpia el lado/destino que ya no aplica al cambiar de
          // forma (p. ej. de gasto con tarjeta a gasto desde cuenta).
          accountId: Value(accountId),
          creditId: Value(creditId),
          toAccountId: Value(toAccountId),
          toCreditId: Value(toCreditId),
          categoryId: Value(categoryId),
          date: Value(date),
          note: Value(note),
          recipientName: Value(recipientName),
          medio: Value(medio),
          installmentPurchaseId: Value(installmentPurchaseId),
          updatedAt: Value(DateTime.now()),
        ),
      );

      // Mantiene la foto del desglose coherente con la edición SIN reescribir
      // la historia:
      // - Deja de ser pago → la foto se va.
      // - Sigue siendo pago al MISMO crédito → se conserva la base histórica
      //   (balanceBefore); si cambió el monto, solo se re-parte sobre esa base.
      //   Un pago pre-v17 (sin foto) sigue sin foto: inventarla con el saldo de
      //   hoy es justo la reconstrucción que el modelo rechaza (sin backfill).
      // - Se VUELVE pago (antes no lo era, o pagaba otro crédito) → foto nueva
      //   sobre el saldo revertido (equivale a crear el pago ahora).
      final isPayment = type == TransactionType.transfer && toCreditId != null;
      final wasPaymentToSameCredit = old.type == TransactionType.transfer &&
          old.toCreditId != null &&
          old.toCreditId == toCreditId;
      if (!isPayment) {
        if (oldSplit != null) {
          await (_db.delete(_db.creditPayments)
                ..where((p) => p.transactionId.equals(id)))
              .go();
        }
      } else if (wasPaymentToSameCredit) {
        if (oldSplit == null) {
          // Pago pre-v17: sigue "sin desglose", cambie lo que cambie.
        } else if (amount == old.amount) {
          // Solo nota/medio/fecha: la foto histórica queda intacta; la fecha
          // denormalizada sí acompaña al movimiento.
          await (_db.update(_db.creditPayments)
                ..where((p) => p.id.equals(oldSplit.id)))
              .write(CreditPaymentsCompanion(paidAt: Value(date)));
        } else {
          // Cambió el monto: re-parte sobre el balanceBefore GUARDADO (la base
          // histórica), no sobre el saldo vivo. La tasa es la vigente (no se
          // versiona): sigue siendo un estimado, como lo rotula la UI.
          final credit = await (_db.select(_db.credits)
                ..where((c) => c.id.equals(toCreditId)))
              .getSingle();
          final split = estimatePaymentSplit(
            balanceBefore: oldSplit.balanceBefore,
            tasaEa: credit.tasaEa,
            amount: amount,
          );
          await (_db.update(_db.creditPayments)
                ..where((p) => p.id.equals(oldSplit.id)))
              .write(CreditPaymentsCompanion(
            amount: Value(amount),
            interestPortion: Value(split.interest),
            paidAt: Value(date),
          ));
        }
      } else {
        if (oldSplit != null) {
          // La foto pertenecía a OTRO crédito: ya no corresponde.
          await (_db.delete(_db.creditPayments)
                ..where((p) => p.transactionId.equals(id)))
              .go();
        }
        // Base del estimado: el saldo SIN el efecto del movimiento viejo
        // (equivale a crear el pago ahora). Como los deltas se aplican netos
        // al final, se descuenta aritméticamente el efecto viejo si caía
        // sobre esta misma tarjeta (p. ej. un gasto con tarjeta que se
        // convierte en pago a esa tarjeta).
        var base = (await (_db.select(_db.credits)
                  ..where((c) => c.id.equals(toCreditId)))
                .getSingle())
            .currentBalance;
        if (old.creditId == toCreditId) {
          base -= old.type == TransactionType.transfer
              ? old.amount
              : -_delta(old.type, old.amount);
        }
        await _recordPaymentSplit(
            transactionId: id,
            creditId: toCreditId,
            amount: amount,
            date: date,
            balanceBefore: base);
      }

      // El avance del plan (cuota de compra a cuotas) se mantiene como
      // revertir + aplicar: su rango 0..N no se cruza en una edición legal y
      // así se conserva la validación del monto exacto de la cuota.
      if (old.installmentPurchaseId != null) {
        await _applyInstallmentDelta(old.installmentPurchaseId!, -1);
      }
      if (installmentPurchaseId != null) {
        await _requireCuotaAmount(installmentPurchaseId, amount);
        await _applyInstallmentDelta(installmentPurchaseId, 1);
      }

      // Aplica los deltas NETOS (una sola escritura por entidad; una edición
      // que no cambia montos ni lados queda en delta 0 y no toca saldos).
      for (final e in accountDeltas.entries) {
        if (e.value != 0) await _applyDelta(e.key, e.value);
      }
      for (final e in creditDeltas.entries) {
        if (e.value != 0) await _applyCreditDelta(e.key, e.value);
      }
    });
  }

  /// Acumula en [accountDeltas]/[creditDeltas] el efecto (sign = 1) o la
  /// reversa (sign = −1) de un movimiento, con la MISMA aritmética de
  /// [_applyMovement], sin escribir nada. Lo usa [updateTransaction] para
  /// aplicar el efecto neto de una edición. El avance de plan NO se acumula
  /// aquí (ver el comentario en updateTransaction).
  void _accumulateMovement(
    Map<int, int> accountDeltas,
    Map<int, int> creditDeltas,
    int sign,
    TransactionType type,
    int amount,
    int? accountId,
    int? toAccountId,
    int? creditId,
    int? toCreditId,
  ) {
    void add(Map<int, int> m, int id, int delta) =>
        m[id] = (m[id] ?? 0) + delta;
    if (type == TransactionType.transfer) {
      if (accountId != null) {
        add(accountDeltas, accountId, -amount * sign);
      } else if (creditId != null) {
        add(creditDeltas, creditId, amount * sign);
      }
      if (toAccountId != null) {
        add(accountDeltas, toAccountId, amount * sign);
      } else if (toCreditId != null) {
        add(creditDeltas, toCreditId, -amount * sign);
      }
    } else {
      final delta = _delta(type, amount) * sign;
      if (accountId != null) {
        add(accountDeltas, accountId, delta);
      } else if (creditId != null) {
        add(creditDeltas, creditId, -delta);
      }
    }
  }

  /// Borra un movimiento y revierte su efecto sobre el/los saldo(s) de cuenta y/o
  /// la(s) deuda(s) de tarjeta, atómicamente (una transferencia devuelve el dinero
  /// a ambos lados; un gasto con tarjeta baja de nuevo la deuda).
  Future<void> deleteTransaction(int id) {
    return _db.transaction(() async {
      final tx = await (_db.select(_db.transactions)
            ..where((t) => t.id.equals(id)))
          .getSingleOrNull();
      if (tx == null) return;
      // Borra primero los COSTOS LIGADOS (4×1000 / comisión): el costo se incurrió
      // por esta transferencia, así que se va con ella. Cada uno revierte su gasto.
      // (El SetNull del FK los dejaría huérfanos como gastos sueltos; aquí los
      // eliminamos a propósito.)
      final children = await (_db.select(_db.transactions)
            ..where((t) => t.linkedTransactionId.equals(id)))
          .get();
      for (final child in children) {
        await (_db.delete(_db.transactions)..where((t) => t.id.equals(child.id)))
            .go();
        await _applyMovement(-1, child.type, child.amount, child.accountId,
            child.toAccountId, child.creditId, child.toCreditId,
            child.installmentPurchaseId);
      }
      // El desglose capital/interés de un pago se va con el pago vía el
      // ON DELETE CASCADE del FK (credit_payments.transaction_id): no hay
      // dinero que revertir en la foto, así que la cascada basta.
      await (_db.delete(_db.transactions)..where((t) => t.id.equals(id))).go();
      await _applyMovement(-1, tx.type, tx.amount, tx.accountId, tx.toAccountId,
          tx.creditId, tx.toCreditId, tx.installmentPurchaseId);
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

  /// Un ingreso o gasto tiene EXACTAMENTE un lado: una cuenta o una tarjeta (un
  /// gasto con tarjeta). Ni ninguno ni ambos. Defensa en la capa de datos.
  void _requireExactlyOneSide(int? accountId, int? creditId) {
    if ((accountId == null) == (creditId == null)) {
      throw ArgumentError(
          'Un ingreso/gasto debe tener exactamente un lado: cuenta o tarjeta');
    }
  }

  /// Una transferencia sale de una cuenta ([fromAccountId], obligatoria) hacia
  /// EXACTAMENTE un destino: otra cuenta ([toAccountId], distinta del origen) o
  /// una tarjeta ([toCreditId], un pago). Si no, "movería" dinero a sí misma o
  /// quedaría sin destino. Defensa en datos, además de la validación del formulario.
  void _requireTransferDestination(
      int? fromAccountId, int? toAccountId, int? toCreditId) {
    if (fromAccountId == null) {
      throw ArgumentError.notNull('fromAccountId');
    }
    if ((toAccountId == null) == (toCreditId == null)) {
      throw ArgumentError(
          'Una transferencia necesita exactamente un destino: cuenta o tarjeta');
    }
    if (toAccountId != null && toAccountId == fromAccountId) {
      throw ArgumentError.value(toAccountId, 'toAccountId',
          'El origen y el destino deben ser cuentas distintas');
    }
  }

  /// La **cuota de una compra a cuotas** ([installmentPurchaseId]) solo es válida
  /// sobre un **gasto desde una cuenta**: `expense` con `accountId` (paga la cuota)
  /// y sin `creditId` (la cuota no es un gasto-con-tarjeta; el plan ya descontó el
  /// cupo desde su pendiente). Ese gasto, además de bajar la cuenta, avanza el plan
  /// (ver [_applyInstallmentDelta]). Defensa en datos. Nula = movimiento normal.
  void _requireInstallmentShape(
      TransactionType type, int? accountId, int? creditId,
      int? installmentPurchaseId) {
    if (installmentPurchaseId == null) return;
    if (type != TransactionType.expense ||
        accountId == null ||
        creditId != null) {
      throw ArgumentError(
          'Una cuota debe ser un gasto desde una cuenta (sin tarjeta como lado)');
    }
  }

  /// Aplica (sign = 1) o revierte (sign = −1) el efecto de un movimiento sobre
  /// el/los saldo(s) de cuenta y/o la(s) deuda(s) de tarjeta, dentro de la
  /// transacción de BD que ya abrió quien llama. Cada extremo es una cuenta
  /// ([accountId]/[toAccountId]) o una tarjeta ([creditId]/[toCreditId]).
  ///
  /// - Ingreso/gasto desde cuenta: ajusta su saldo con el signo de [_delta].
  /// - Ingreso/gasto con tarjeta: ajusta su DEUDA al revés del saldo de un activo
  ///   (un gasto SUBE la deuda; un reembolso la baja).
  /// - Transferencia: el origen (cuenta) pierde [amount]; el destino lo recibe si
  ///   es cuenta, o —si es tarjeta— se abona y su deuda BAJA (pago de tarjeta).
  /// - Cuota de un plan ([installmentPurchaseId]): un gasto desde cuenta que,
  ///   además de bajar el banco, **avanza el plan** (+1 cuota al aplicar, −1 al
  ///   revertir), bajando su pendiente.
  Future<void> _applyMovement(
    int sign,
    TransactionType type,
    int amount,
    int? accountId,
    int? toAccountId,
    int? creditId,
    int? toCreditId,
    int? installmentPurchaseId,
  ) async {
    if (type == TransactionType.transfer) {
      // Origen: una cuenta (pierde el monto) o —caso raro de un avance de efectivo
      // heredado de la migración, una tarjeta como origen— su deuda SUBE.
      if (accountId != null) {
        await _applyDelta(accountId, -amount * sign);
      } else if (creditId != null) {
        await _applyCreditDelta(creditId, amount * sign);
      }
      // Destino: otra cuenta (recibe) o una tarjeta (se abona → baja la deuda).
      if (toAccountId != null) {
        await _applyDelta(toAccountId, amount * sign);
      } else if (toCreditId != null) {
        await _applyCreditDelta(toCreditId, -amount * sign);
      }
    } else {
      final delta = _delta(type, amount) * sign;
      if (accountId != null) {
        await _applyDelta(accountId, delta);
      } else if (creditId != null) {
        // En una tarjeta la deuda se mueve al revés del saldo de un activo: un
        // gasto (delta negativo) SUBE la deuda; un reembolso (positivo) la baja.
        await _applyCreditDelta(creditId, -delta);
      }
      // Doble efecto de la cuota: el plan avanza una cuota (sign=+1) o la revierte
      // (sign=−1). Es ORTOGONAL al lado-cuenta de arriba: el banco ya bajó; aquí
      // baja el pendiente del plan. El guard de [_requireInstallmentShape]
      // garantiza que esto solo pasa en un `expense` con `accountId`.
      if (installmentPurchaseId != null) {
        // Al APLICAR (sign>0), el monto debe ser EXACTAMENTE la próxima cuota del
        // calendario: si difiere, el banco y el pendiente del plan se
        // desincronizarían sin un interés que lo respalde. Al revertir no se valida
        // (se deshace lo que ya existía).
        if (sign > 0) {
          await _requireCuotaAmount(installmentPurchaseId, amount);
        }
        await _applyInstallmentDelta(installmentPurchaseId, sign);
      }
    }
  }

  /// Cuánto cambia el saldo de la cuenta afectada: +monto si es ingreso, −monto
  /// si es gasto (las transferencias no pasan por aquí; ver [_applyMovement]).
  int _delta(TransactionType type, int amount) =>
      type == TransactionType.income ? amount : -amount;

  /// Aplica un cambio al saldo de una cuenta (lectura-modificación-escritura,
  /// segura porque SIEMPRE se llama dentro de `_db.transaction()`). Todas las
  /// cuentas son activos: el saldo cambia con el signo de [delta] tal cual.
  ///
  /// Tras la unificación N36/N37 la tarjeta vive como `Credit` y ninguna cuenta es
  /// tarjeta, así que ya NO se invierte el signo para tarjetaCredito (lo que antes
  /// hacía que un gasto subiera la deuda; ahora esa deuda la mueve
  /// [_applyCreditDelta] sobre el `Credit`).
  Future<void> _applyDelta(int accountId, int delta) async {
    final account = await (_db.select(_db.accounts)
          ..where((a) => a.id.equals(accountId)))
        .getSingle();
    await (_db.update(_db.accounts)..where((a) => a.id.equals(accountId))).write(
      AccountsCompanion(
        balance: Value(account.balance + delta),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Aplica un cambio a la DEUDA de una tarjeta-`Credit` (`currentBalance`),
  /// dentro de la transacción de BD que ya abrió quien llama. [debtDelta] > 0 sube
  /// la deuda (un gasto con tarjeta); < 0 la baja (un pago o reembolso). Al quedar
  /// en 0 marca la tarjeta saldada (isPaid/settledAt), como `registerPayment`; si
  /// vuelve a deber, la reactiva (como `reopen`).
  ///
  /// **Rechaza** (no capa) una operación que bajaría la deuda por debajo de 0: un
  /// pago/reembolso por encima de la deuda no genera saldo a favor en este modelo.
  /// Capar en silencio perdía el sobrante y al **revertir** (borrar/editar) dejaba
  /// dinero fantasma — la deuda crecía en vez de restaurarse, rompiendo la
  /// reversibilidad. Como va dentro de `_db.transaction`, el throw hace rollback
  /// atómico. Es defensa en datos: la UI de abono ya limita el monto a la deuda.
  Future<void> _applyCreditDelta(int creditId, int debtDelta) async {
    final credit = await (_db.select(_db.credits)
          ..where((c) => c.id.equals(creditId)))
        .getSingle();
    final newBalance = credit.currentBalance + debtDelta;
    if (newBalance < 0) {
      throw CreditOverpaymentException(credit.name, credit.currentBalance);
    }
    await (_db.update(_db.credits)..where((c) => c.id.equals(creditId))).write(
      CreditsCompanion(
        currentBalance: Value(newBalance),
        updatedAt: Value(DateTime.now()),
      ),
    );
    await _reevaluateCreditSettled(creditId);
  }

  /// Regla ÚNICA del saldado de una tarjeta-`Credit`, re-evaluada cada vez que
  /// cambia una condición que lo veta (auditoría final M7): la tarjeta se salda
  /// cuando el rotativo está en 0 **y** no cobra cuota de manejo **y** no tiene
  /// compras a cuotas activas — y se REABRE si alguna vuelve (deber de nuevo,
  /// revertir la última cuota de un plan). Sin la re-evaluación, una tarjeta
  /// cuyo rotativo llegó a $0 con planes activos quedaba imposible de saldar al
  /// terminar las cuotas (ningún pago volvía a dispararla).
  ///
  /// Por qué no se salda con condiciones vivas: el pendiente de las cuotas es
  /// deuda real que vive aparte (saldarla dejaría el plan huérfano) y la cuota
  /// de manejo es un producto que el banco sigue cobrando cada mes (saldarla la
  /// sacaría de la lista activa y el barrido —y el DTI— dejarían de verla).
  /// Va dentro de la transacción de BD que ya abrió quien llama.
  Future<void> _reevaluateCreditSettled(int creditId) async {
    final credit = await (_db.select(_db.credits)
          ..where((c) => c.id.equals(creditId)))
        .getSingle();
    final paid = credit.currentBalance == 0 &&
        (credit.cuotaManejo ?? 0) == 0 &&
        !await _hasActivePlans(creditId);
    if (paid == credit.isPaid) return;
    await (_db.update(_db.credits)..where((c) => c.id.equals(creditId))).write(
      CreditsCompanion(
        isPaid: Value(paid),
        settledAt: Value(paid ? DateTime.now() : null),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Fotografía el desglose capital/interés de un **pago a crédito** (Oleada 2,
  /// slice 4), dentro de la transacción de BD que ya abrió quien llama y ANTES
  /// de aplicar el pago (el `currentBalance` leído aquí es el saldo previo, la
  /// base del estimado). Informativo: no mueve dinero; el pago baja la deuda por
  /// su monto completo en [_applyCreditDelta].
  Future<void> _recordPaymentSplit({
    required int transactionId,
    required int creditId,
    required int amount,
    required DateTime date,
    int? balanceBefore,
  }) async {
    final credit = await (_db.select(_db.credits)
          ..where((c) => c.id.equals(creditId)))
        .getSingle();
    final base = balanceBefore ?? credit.currentBalance;
    final split = estimatePaymentSplit(
      balanceBefore: base,
      tasaEa: credit.tasaEa,
      amount: amount,
    );
    await _db.into(_db.creditPayments).insert(
          CreditPaymentsCompanion.insert(
            creditId: creditId,
            transactionId: transactionId,
            amount: amount,
            interestPortion: split.interest,
            balanceBefore: base,
            paidAt: date,
          ),
        );
  }

  /// Una cuota debe cobrar **exactamente** la próxima cuota del calendario del plan
  /// (`nextInstallmentAmount`; la última absorbe el residuo del redondeo). Si el
  /// monto difiere, el banco bajaría una cosa y el pendiente del plan otra, sin un
  /// interés que lo respalde → estado incoherente. **Rechaza** (rollback atómico
  /// dentro de `_db.transaction`). Defensa en datos: la UI fija el monto.
  Future<void> _requireCuotaAmount(int planId, int amount) async {
    final plan = await (_db.select(_db.installmentPurchases)
          ..where((p) => p.id.equals(planId)))
        .getSingle();
    final expected = nextInstallmentAmount(plan).pesos;
    if (amount != expected) {
      throw ArgumentError.value(amount, 'amount',
          'La cuota debe ser exactamente $expected (la próxima cuota del plan)');
    }
  }

  /// ¿La tarjeta [creditId] tiene compras a cuotas **activas** (no saldadas)? Su
  /// pendiente es deuda real aunque no esté en el saldo rotativo, así que la
  /// tarjeta no debe marcarse saldada mientras existan.
  Future<bool> _hasActivePlans(int creditId) async {
    final rows = await (_db.select(_db.installmentPurchases)
          ..where((p) => p.creditId.equals(creditId) & p.isSettled.equals(false))
          ..limit(1))
        .get();
    return rows.isNotEmpty;
  }

  /// Avanza ([installmentsDelta] = +1) o revierte (−1) **una cuota** de una compra
  /// a cuotas (`InstallmentPurchase.installmentsPaid`), dentro de la transacción de
  /// BD que ya abrió quien llama. Bajar el pendiente del plan es el otro efecto de
  /// pagar una cuota (el banco ya bajó en [_applyDelta]).
  ///
  /// **Rechaza** (no capa) un avance que dejaría las cuotas pagadas fuera de
  /// `0..installments`: no se puede pagar una cuota de más (la N+1) ni revertir por
  /// debajo de 0. Como va dentro de `_db.transaction`, el throw hace rollback
  /// atómico (defensa en datos, como [_applyCreditDelta]). Al llegar a `installments`
  /// marca el plan saldado (isSettled/settledAt); si baja, lo reactiva.
  Future<void> _applyInstallmentDelta(
      int planId, int installmentsDelta) async {
    final plan = await (_db.select(_db.installmentPurchases)
          ..where((p) => p.id.equals(planId)))
        .getSingle();
    final newPaid = plan.installmentsPaid + installmentsDelta;
    if (newPaid < 0 || newPaid > plan.installments) {
      throw ArgumentError.value(
          installmentsDelta,
          'installmentsDelta',
          'El avance dejaría las cuotas pagadas fuera de 0..${plan.installments} '
              '(pagadas: ${plan.installmentsPaid})');
    }
    final settled = newPaid == plan.installments;
    await (_db.update(_db.installmentPurchases)
          ..where((p) => p.id.equals(planId)))
        .write(
      InstallmentPurchasesCompanion(
        installmentsPaid: Value(newPaid),
        isSettled: Value(settled),
        settledAt: Value(settled ? DateTime.now() : null),
        updatedAt: Value(DateTime.now()),
      ),
    );
    // Saldar/reactivar el plan cambia una condición del saldado de su tarjeta:
    // la última cuota de una tarjeta con rotativo ya en $0 debe saldarla (y
    // revertir esa cuota debe reabrirla) — auditoría final M7.
    await _reevaluateCreditSettled(plan.creditId);
  }
}
