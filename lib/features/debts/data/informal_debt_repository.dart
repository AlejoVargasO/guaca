import 'package:drift/drift.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/informal_debts_table.dart';

/// Acceso a datos de las **deudas informales** (gota a gota, fiado, familiares).
///
/// El saldo de cada deuda es derivado: la suma de sus movimientos
/// ([InformalDebtEntries]). Exponemos las deudas y sus movimientos como dos
/// streams; el provider los combina (así evitamos agregación SQL frágil).
class InformalDebtRepository {
  final AppDatabase _db;

  InformalDebtRepository(this._db);

  /// Deudas activas (no saldadas), más recientes primero. Reactivo.
  Stream<List<InformalDebt>> watchActiveDebts() {
    return (_db.select(_db.informalDebts)
          ..where((d) => d.isPaid.equals(false))
          ..orderBy([(d) => OrderingTerm.desc(d.createdAt)]))
        .watch();
  }

  /// Deudas saldadas (historial). Reactivo.
  Stream<List<InformalDebt>> watchSettledDebts() {
    return (_db.select(_db.informalDebts)
          ..where((d) => d.isPaid.equals(true))
          ..orderBy([(d) => OrderingTerm.desc(d.settledAt)]))
        .watch();
  }

  /// Todos los movimientos de deuda (para derivar saldos en el provider).
  Stream<List<InformalDebtEntry>> watchAllEntries() {
    return _db.select(_db.informalDebtEntries).watch();
  }

  /// Crea una deuda informal con su primer movimiento (el monto inicial, que
  /// aumenta lo adeudado), de forma atómica. Devuelve el id de la deuda.
  Future<int> createDebt({
    required InformalDebtType type,
    required String personName,
    String? description,
    required int initialAmount,
    bool hasInterest = false,
    double? interestRate,
    InterestFrequency? interestFrequency,
    DateTime? date,
  }) {
    return _db.transaction(() async {
      final id = await _db
          .into(_db.informalDebts)
          .insert(
            InformalDebtsCompanion.insert(
              type: type,
              personName: personName,
              description: Value(description),
              hasInterest: Value(hasInterest),
              interestRate: Value(interestRate),
              interestFrequency: Value(interestFrequency),
            ),
          );
      await _db
          .into(_db.informalDebtEntries)
          .insert(
            InformalDebtEntriesCompanion.insert(
              debtId: id,
              amount: initialAmount,
              date: date ?? DateTime.now(),
              note: const Value('Monto inicial'),
            ),
          );
      return id;
    });
  }

  /// Registra un movimiento: + aumenta la deuda, − es un abono.
  Future<void> addEntry({
    required int debtId,
    required int amount,
    DateTime? date,
    String? note,
  }) {
    return _db
        .into(_db.informalDebtEntries)
        .insert(
          InformalDebtEntriesCompanion.insert(
            debtId: debtId,
            amount: amount,
            date: date ?? DateTime.now(),
            note: Value(note),
          ),
        );
  }

  /// Edita los datos de una deuda informal (nombre, tipo, descripción e interés)
  /// sin tocar sus movimientos. Antes solo se podía borrar y recrear.
  Future<void> updateDebt({
    required int id,
    required InformalDebtType type,
    required String personName,
    String? description,
    required bool hasInterest,
    double? interestRate,
    InterestFrequency? interestFrequency,
  }) {
    return (_db.update(_db.informalDebts)..where((d) => d.id.equals(id))).write(
      InformalDebtsCompanion(
        type: Value(type),
        personName: Value(personName),
        description: Value(description),
        hasInterest: Value(hasInterest),
        interestRate: Value(hasInterest ? interestRate : null),
        interestFrequency: Value(hasInterest ? interestFrequency : null),
      ),
    );
  }

  /// Marca la deuda como saldada.
  Future<void> settle(int id) {
    return (_db.update(_db.informalDebts)..where((d) => d.id.equals(id))).write(
      InformalDebtsCompanion(
        isPaid: const Value(true),
        settledAt: Value(DateTime.now()),
      ),
    );
  }

  /// Reabre una deuda saldada (vuelve a activas).
  Future<void> reopen(int id) {
    return (_db.update(_db.informalDebts)..where((d) => d.id.equals(id))).write(
      InformalDebtsCompanion(
        isPaid: const Value(false),
        settledAt: const Value(null),
      ),
    );
  }

  /// Borra la deuda y sus movimientos, de forma atómica. El borrado de los
  /// movimientos es explícito (no dependemos de `PRAGMA foreign_keys`, que en
  /// SQLite está apagado por defecto), aunque la FK declare `cascade`.
  Future<void> deleteDebt(int id) {
    return _db.transaction(() async {
      await (_db.delete(
        _db.informalDebtEntries,
      )..where((e) => e.debtId.equals(id))).go();
      await (_db.delete(_db.informalDebts)..where((d) => d.id.equals(id))).go();
    });
  }
}
