import 'package:drift/drift.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/features/debts/domain/card_fee.dart';

/// Acceso a datos de los **créditos formales** (tarjetas y préstamos).
class CreditRepository {
  final AppDatabase _db;

  CreditRepository(this._db);

  /// Créditos activos (no saldados), más recientes primero. Reactivo.
  Stream<List<Credit>> watchActiveCredits() {
    return (_db.select(_db.credits)
          ..where((c) => c.isPaid.equals(false))
          ..orderBy([(c) => OrderingTerm.desc(c.createdAt)]))
        .watch();
  }

  /// Créditos saldados (historial). Reactivo.
  Stream<List<Credit>> watchSettledCredits() {
    return (_db.select(_db.credits)
          ..where((c) => c.isPaid.equals(true))
          ..orderBy([(c) => OrderingTerm.desc(c.settledAt)]))
        .watch();
  }

  /// TODOS los créditos (activos y saldados). Para resolver la fuente de un
  /// pago fijo con tarjeta: una saldada sigue existiendo y es usable.
  Stream<List<Credit>> watchAllCredits() {
    return (_db.select(
      _db.credits,
    )..orderBy([(c) => OrderingTerm.desc(c.createdAt)])).watch();
  }

  /// Reabre un crédito saldado (vuelve a activos). Si quedó en saldo 0, se deja
  /// en 0 para que el usuario lo corrija con "Editar saldo". Si tenía cuota de
  /// manejo, **reagenda** el próximo cobro al siguiente ciclo: así no se dispara
  /// una ráfaga de cargos retroactivos por los meses que estuvo archivada.
  Future<void> reopen(int id) async {
    final c = await (_db.select(
      _db.credits,
    )..where((x) => x.id.equals(id))).getSingleOrNull();
    if (c == null) return;
    final hasFee = c.type == CreditType.creditCard && (c.cuotaManejo ?? 0) > 0;
    await (_db.update(_db.credits)..where((x) => x.id.equals(id))).write(
      CreditsCompanion(
        isPaid: const Value(false),
        settledAt: const Value(null),
        cuotaManejoNextCharge: hasFee
            ? Value(
                firstCuotaManejoCharge(
                  DateTime.now(),
                  cuotaManejoChargeDay(c.cutDay),
                ),
              )
            : const Value.absent(),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Avanza el próximo cobro de cuota de manejo (lo usa el barrido tras cobrar).
  Future<void> setCuotaManejoNextCharge(int id, DateTime next) {
    return (_db.update(_db.credits)..where((c) => c.id.equals(id))).write(
      CreditsCompanion(
        cuotaManejoNextCharge: Value(next),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Crea una tarjeta de crédito.
  Future<int> createCard({
    required String name,
    String? institutionCode,
    required int currentBalance,
    required double tasaEa,
    int? creditLimit,
    int? cutDay,
    int? paymentDueDay,
    required MinPaymentType minPaymentType,
    required double minPaymentValue,
    int? minPaymentFloor,
    CreditModality? modality,
    int? cuotaManejo,
  }) {
    final nextCharge = (cuotaManejo != null && cuotaManejo > 0)
        ? firstCuotaManejoCharge(DateTime.now(), cuotaManejoChargeDay(cutDay))
        : null;
    return _db
        .into(_db.credits)
        .insert(
          CreditsCompanion.insert(
            type: CreditType.creditCard,
            name: name,
            institutionCode: Value(institutionCode),
            currentBalance: currentBalance,
            tasaEa: tasaEa,
            creditLimit: Value(creditLimit),
            cutDay: Value(cutDay),
            paymentDueDay: Value(paymentDueDay),
            minPaymentType: Value(minPaymentType),
            minPaymentValue: Value(minPaymentValue),
            minPaymentFloor: Value(minPaymentFloor),
            modality: Value(modality),
            cuotaManejo: Value(cuotaManejo),
            cuotaManejoNextCharge: Value(nextCharge),
          ),
        );
  }

  /// Edita una tarjeta existente (corrige saldo, tasa, mínimo, cupo, etc.) sin
  /// perder su historial (createdAt). H10: antes no se podía editar un crédito.
  ///
  /// [currentBalance] null = NO tocar el saldo: el valor vivo pudo moverse
  /// mientras la hoja estaba abierta (un cobro de cuota de manejo en el
  /// onResume) y reescribirlo con el precargado descuadraba deuda y
  /// movimientos (auditoría final L18).
  Future<void> updateCard({
    required int id,
    required String name,
    String? institutionCode,
    int? currentBalance,
    required double tasaEa,
    int? creditLimit,
    int? cutDay,
    int? paymentDueDay,
    required MinPaymentType minPaymentType,
    required double minPaymentValue,
    int? minPaymentFloor,
    CreditModality? modality,
    int? cuotaManejo,
  }) async {
    await _db.transaction(() async {
      final existing = await (_db.select(
        _db.credits,
      )..where((c) => c.id.equals(id))).getSingleOrNull();
      if (existing == null) return;
      // Lifecycle del cobro automático: al ACTIVAR la cuota (antes 0/null) se
      // agenda el primer cobro; al DESACTIVAR se borra; si solo cambia el monto,
      // se conserva el calendario en curso.
      final oldFee = existing.cuotaManejo ?? 0;
      final newFee = cuotaManejo ?? 0;
      final DateTime? nextCharge;
      if (newFee <= 0) {
        nextCharge = null;
      } else if (oldFee > 0 && existing.cuotaManejoNextCharge != null) {
        nextCharge = existing.cuotaManejoNextCharge;
      } else {
        nextCharge = firstCuotaManejoCharge(
          DateTime.now(),
          cuotaManejoChargeDay(cutDay),
        );
      }
      await (_db.update(_db.credits)..where((c) => c.id.equals(id))).write(
        CreditsCompanion(
          name: Value(name),
          institutionCode: Value(institutionCode),
          currentBalance: currentBalance == null
              ? const Value.absent()
              : Value(currentBalance),
          tasaEa: Value(tasaEa),
          creditLimit: Value(creditLimit),
          cutDay: Value(cutDay),
          paymentDueDay: Value(paymentDueDay),
          minPaymentType: Value(minPaymentType),
          minPaymentValue: Value(minPaymentValue),
          minPaymentFloor: Value(minPaymentFloor),
          modality: Value(modality),
          cuotaManejo: Value(cuotaManejo),
          cuotaManejoNextCharge: Value(nextCharge),
          updatedAt: Value(DateTime.now()),
        ),
      );
      // Quitar la cuota de manejo (o dejar el saldo en 0) puede destrabar el
      // saldado que esas condiciones vetaban (auditoría final M7).
      await _reevaluateSettled(id);
    });
  }

  /// Regla del saldado (espejo de `TransactionRepository._reevaluateCreditSettled`,
  /// la fuente de la regla): saldada si rotativo 0 + sin cuota de manejo + sin
  /// compras a cuotas activas; se reabre si alguna condición vuelve. Se invoca
  /// tras ediciones que cambian esas condiciones sin pasar por un movimiento.
  Future<void> _reevaluateSettled(int id) async {
    final credit = await (_db.select(
      _db.credits,
    )..where((c) => c.id.equals(id))).getSingleOrNull();
    if (credit == null) return;
    final hasPlans =
        await (_db.select(_db.installmentPurchases)
              ..where((p) => p.creditId.equals(id) & p.isSettled.equals(false))
              ..limit(1))
            .get();
    final paid =
        credit.currentBalance == 0 &&
        (credit.cuotaManejo ?? 0) == 0 &&
        hasPlans.isEmpty;
    if (paid == credit.isPaid) return;
    await (_db.update(_db.credits)..where((c) => c.id.equals(id))).write(
      CreditsCompanion(
        isPaid: Value(paid),
        settledAt: Value(paid ? DateTime.now() : null),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Crea un préstamo de sistema francés.
  Future<int> createLoan({
    required String name,
    String? institutionCode,
    required int principal,
    required double tasaEa,
    required int termMonths,
    int? paymentDueDay,
    DateTime? startDate,
  }) {
    return _db
        .into(_db.credits)
        .insert(
          CreditsCompanion.insert(
            type: CreditType.loan,
            name: name,
            institutionCode: Value(institutionCode),
            currentBalance: principal,
            principalOriginal: Value(principal),
            tasaEa: tasaEa,
            termMonths: Value(termMonths),
            paymentDueDay: Value(paymentDueDay),
            startDate: Value(startDate),
          ),
        );
  }

  /// Edita un préstamo. La cuota se RECALCULA desde saldo/tasa/plazo, así que
  /// editar esos campos actualiza la cuota mostrada sin guardar un dato redundante.
  /// [currentBalance] null = no tocar el saldo (mismo dirty-check que updateCard).
  Future<void> updateLoan({
    required int id,
    required String name,
    String? institutionCode,
    int? currentBalance,
    required int principal,
    required double tasaEa,
    required int termMonths,
    int? paymentDueDay,
  }) {
    return (_db.update(_db.credits)..where((c) => c.id.equals(id))).write(
      CreditsCompanion(
        name: Value(name),
        institutionCode: Value(institutionCode),
        currentBalance: currentBalance == null
            ? const Value.absent()
            : Value(currentBalance),
        principalOriginal: Value(principal),
        tasaEa: Value(tasaEa),
        termMonths: Value(termMonths),
        paymentDueDay: Value(paymentDueDay),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Registra un abono al crédito: baja el saldo de forma atómica y, si llega a
  /// 0 o menos, lo marca como saldado **salvo que tenga compras a cuotas activas o
  /// cobre cuota de manejo** (su pendiente / su cobro mensual siguen siendo deuda
  /// viva; saldarla dejaría el plan huérfano o cortaría la cuota en silencio).
  Future<void> registerPayment(int id, int amount) {
    return _db.transaction(() async {
      final credit = await (_db.select(
        _db.credits,
      )..where((c) => c.id.equals(id))).getSingleOrNull();
      if (credit == null) return;
      final newBalance = credit.currentBalance - amount;
      final hasPlans =
          await (_db.select(_db.installmentPurchases)
                ..where(
                  (p) => p.creditId.equals(id) & p.isSettled.equals(false),
                )
                ..limit(1))
              .get();
      final paid =
          newBalance <= 0 && hasPlans.isEmpty && (credit.cuotaManejo ?? 0) == 0;
      await (_db.update(_db.credits)..where((c) => c.id.equals(id))).write(
        CreditsCompanion(
          currentBalance: Value(paid ? 0 : newBalance),
          isPaid: Value(paid),
          settledAt: paid ? Value(DateTime.now()) : const Value.absent(),
          updatedAt: Value(DateTime.now()),
        ),
      );
    });
  }

  /// Actualiza el saldo manualmente (p. ej. al refrescar con el extracto).
  Future<void> updateBalance(int id, int currentBalance) async {
    await (_db.update(_db.credits)..where((c) => c.id.equals(id))).write(
      CreditsCompanion(
        currentBalance: Value(currentBalance),
        updatedAt: Value(DateTime.now()),
      ),
    );
    await _reevaluateSettled(id);
  }

  /// Borra un crédito de forma permanente. **No** se puede si tiene movimientos
  /// (gastos cargados con `credit_id` o pagos recibidos con `to_credit_id`) ni si
  /// tiene **compras a cuotas** (`installment_purchases`): borraría su historial y
  /// el FK RESTRICT lo impediría con una SqliteException cruda. En esos casos lanza
  /// un [StateError] claro para que la UI avise; un crédito con movimientos o
  /// planes se salda/archiva, no se borra. El mensaje nombra el tipo real
  /// (tarjeta o préstamo): "La tarjeta tiene movimientos" desconcertaba al
  /// dueño de un préstamo (auditoría final L31).
  Future<void> deleteCredit(Credit credit) async {
    final noun = credit.type == CreditType.creditCard
        ? 'La tarjeta'
        : 'El préstamo';
    final hasTx =
        await (_db.select(_db.transactions)
              ..where(
                (t) =>
                    t.creditId.equals(credit.id) |
                    t.toCreditId.equals(credit.id),
              )
              ..limit(1))
            .get();
    if (hasTx.isNotEmpty) {
      throw StateError('$noun tiene movimientos registrados');
    }
    final hasPlans =
        await (_db.select(_db.installmentPurchases)
              ..where((p) => p.creditId.equals(credit.id))
              ..limit(1))
            .get();
    if (hasPlans.isNotEmpty) {
      throw StateError('$noun tiene compras a cuotas registradas');
    }
    // Pagos fijos ligados a la tarjeta (v18): borrarla dejaría reglas
    // huérfanas (mismo criterio que las cuentas: primero reasignar/borrar).
    final hasRules =
        await (_db.select(_db.recurringRules)
              ..where((r) => r.creditId.equals(credit.id))
              ..limit(1))
            .get();
    if (hasRules.isNotEmpty) {
      throw StateError('$noun tiene pagos fijos ligados');
    }
    await (_db.delete(_db.credits)..where((c) => c.id.equals(credit.id))).go();
  }
}
