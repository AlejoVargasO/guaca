import 'package:drift/drift.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/credits_table.dart';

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
  }) {
    return _db.into(_db.credits).insert(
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
    return _db.into(_db.credits).insert(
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

  /// Registra un abono al crédito: baja el saldo de forma atómica y, si llega a
  /// 0 o menos, lo marca como saldado.
  Future<void> registerPayment(int id, int amount) {
    return _db.transaction(() async {
      final credit = await (_db.select(_db.credits)
            ..where((c) => c.id.equals(id)))
          .getSingleOrNull();
      if (credit == null) return;
      final newBalance = credit.currentBalance - amount;
      final paid = newBalance <= 0;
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
  Future<void> updateBalance(int id, int currentBalance) {
    return (_db.update(_db.credits)..where((c) => c.id.equals(id))).write(
      CreditsCompanion(
        currentBalance: Value(currentBalance),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Borra un crédito de forma permanente.
  Future<void> deleteCredit(int id) {
    return (_db.delete(_db.credits)..where((c) => c.id.equals(id))).go();
  }
}
