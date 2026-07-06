import 'package:drift/drift.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/credits_table.dart';

/// Acceso a datos de las **compras a cuotas** (`InstallmentPurchases`): planes de
/// MSI o diferido con interés cargados a una tarjeta (N36/N37 Etapa 3, Modelo C).
///
/// Un plan **no** crea transacción ni toca `Credit.currentBalance` al nacer: su
/// pendiente se deriva del calendario y resta del cupo y de "Tu dinero". El
/// avance de `installmentsPaid` lo hace el `TransactionRepository` al registrar
/// una cuota (un `expense` con `installmentPurchaseId`), para que el avance vaya
/// SIEMPRE atado a un pago real.
class InstallmentRepository {
  final AppDatabase _db;

  InstallmentRepository(this._db);

  /// Planes activos (no saldados), más recientes primero. Reactivo.
  Stream<List<InstallmentPurchase>> watchActivePlans() {
    return (_db.select(_db.installmentPurchases)
          ..where((p) => p.isSettled.equals(false))
          ..orderBy([(p) => OrderingTerm.desc(p.createdAt)]))
        .watch();
  }

  /// Planes (activos y saldados) de una tarjeta concreta. Reactivo.
  Stream<List<InstallmentPurchase>> watchPlansForCredit(int creditId) {
    return (_db.select(_db.installmentPurchases)
          ..where((p) => p.creditId.equals(creditId))
          ..orderBy([(p) => OrderingTerm.desc(p.createdAt)]))
        .watch();
  }

  /// Crea un plan de compra a cuotas. No mueve saldo ni deuda: el pendiente se
  /// deriva del calendario. [tasaEa] 0 = MSI; > 0 = diferido con interés.
  Future<int> createPlan({
    required int creditId,
    required String description,
    int? categoryId,
    required int principal,
    required int installments,
    double tasaEa = 0,
    required DateTime purchaseDate,
  }) {
    if (principal <= 0) {
      throw ArgumentError.value(principal, 'principal', 'debe ser positivo');
    }
    if (installments <= 0) {
      throw ArgumentError.value(
        installments,
        'installments',
        'debe ser al menos 1',
      );
    }
    return _db.transaction(() async {
      // Defensa en datos: un plan a cuotas solo cuelga de una **tarjeta de crédito
      // activa**. El FK garantiza que el crédito exista, pero no que sea
      // `creditCard` (no un préstamo) ni que esté activa (no saldada/archivada);
      // colgar un plan de un préstamo o de una tarjeta saldada descuadraría cupo y
      // "Tu dinero".
      final credit = await (_db.select(
        _db.credits,
      )..where((c) => c.id.equals(creditId))).getSingleOrNull();
      if (credit == null || credit.type != CreditType.creditCard) {
        throw StateError('Una compra a cuotas debe cargarse a una tarjeta');
      }
      if (credit.isPaid) {
        throw StateError(
          'No se puede cargar una compra a cuotas a una tarjeta saldada',
        );
      }
      return _db
          .into(_db.installmentPurchases)
          .insert(
            InstallmentPurchasesCompanion.insert(
              creditId: creditId,
              description: description,
              categoryId: Value(categoryId),
              principal: principal,
              installments: installments,
              tasaEa: Value(tasaEa),
              purchaseDate: purchaseDate,
            ),
          );
    });
  }

  /// Edita los datos descriptivos/financieros de un plan. **No** se puede cambiar
  /// `principal`, `installments` ni `tasaEa` si ya hay cuotas pagadas: cualquiera
  /// de los tres reescribe el calendario de amortización retroactivamente, así que
  /// el pendiente (y "Tu dinero") saltarían sin que entre ni salga plata. Con
  /// cuotas pagadas solo se editan descripción/categoría. La UI lo evita; aquí va
  /// la defensa en datos.
  Future<void> updatePlan({
    required int id,
    required String description,
    int? categoryId,
    required int principal,
    required int installments,
    required double tasaEa,
  }) async {
    if (principal <= 0) {
      throw ArgumentError.value(principal, 'principal', 'debe ser positivo');
    }
    if (installments <= 0) {
      throw ArgumentError.value(
        installments,
        'installments',
        'debe ser al menos 1',
      );
    }
    final plan = await (_db.select(
      _db.installmentPurchases,
    )..where((p) => p.id.equals(id))).getSingleOrNull();
    if (plan == null) return;
    // tasaEa es double: comparar con epsilon (no por igualdad exacta).
    final rateChanged = (tasaEa - plan.tasaEa).abs() > 1e-9;
    if (plan.installmentsPaid > 0 &&
        (principal != plan.principal ||
            installments != plan.installments ||
            rateChanged)) {
      throw StateError(
        'No se puede cambiar el monto, el número de cuotas ni la tasa de un '
        'plan con cuotas ya pagadas',
      );
    }
    await (_db.update(
      _db.installmentPurchases,
    )..where((p) => p.id.equals(id))).write(
      InstallmentPurchasesCompanion(
        description: Value(description),
        categoryId: Value(categoryId),
        principal: Value(principal),
        installments: Value(installments),
        tasaEa: Value(tasaEa),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Borra un plan. Sus cuotas ya registradas quedan como gastos categorizados
  /// normales (el FK `installment_purchase_id` es `SetNull`), conservando el
  /// historial. **Cuidado:** si el plan tenía pendiente > 0, ese pendiente
  /// desaparece de "Tu dinero" (sube el patrimonio, como si se condonara la
  /// deuda). Es una acción deliberada; la UI la confirma.
  Future<void> deletePlan(int id) {
    return (_db.delete(
      _db.installmentPurchases,
    )..where((p) => p.id.equals(id))).go();
  }
}
