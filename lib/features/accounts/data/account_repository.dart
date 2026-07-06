import 'package:drift/drift.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';

/// Acceso a datos de las cuentas. Encapsula todas las consultas a Drift para
/// que el resto de la app no sepa de SQL: solo pide "dame las cuentas",
/// "crea una", etc.
class AccountRepository {
  final AppDatabase _db;

  AccountRepository(this._db);

  /// Stream reactivo de las cuentas activas (no archivadas), más recientes
  /// primero. Al ser un `Stream`, la UI se redibuja sola cuando algo cambia.
  Stream<List<Account>> watchActiveAccounts() {
    return (_db.select(_db.accounts)
          ..where((a) => a.archived.equals(false))
          ..orderBy([(a) => OrderingTerm.desc(a.createdAt)]))
        .watch();
  }

  /// Stream de las cuentas **archivadas** (para la vista "Archivadas", donde se
  /// pueden restaurar o eliminar definitivamente).
  Stream<List<Account>> watchArchivedAccounts() {
    return (_db.select(_db.accounts)
          ..where((a) => a.archived.equals(true))
          ..orderBy([(a) => OrderingTerm.desc(a.updatedAt)]))
        .watch();
  }

  /// Todas las cuentas (activas y archivadas). Lo usa el formulario de
  /// movimientos para poder mostrar la cuenta de un movimiento aunque esté
  /// archivada (evita el desplegable en blanco).
  Stream<List<Account>> watchAllAccounts() {
    return (_db.select(
      _db.accounts,
    )..orderBy([(a) => OrderingTerm.desc(a.createdAt)])).watch();
  }

  /// Crea una cuenta nueva y devuelve su id.
  Future<int> createAccount({
    required String name,
    required AccountType type,
    String? institutionCode,
    required int balance,
    bool gmfExempt = false,
    double? interestRateEa,
  }) {
    return _db
        .into(_db.accounts)
        .insert(
          AccountsCompanion.insert(
            name: name,
            type: type,
            institutionCode: Value(institutionCode),
            balance: Value(balance),
            gmfExempt: Value(gmfExempt),
            interestRateEa: Value(interestRateEa),
          ),
        );
  }

  /// Reemplaza una cuenta existente (para editar nombre, saldo, etc.).
  Future<bool> updateAccount(Account account) {
    return _db
        .update(_db.accounts)
        .replace(account.copyWith(updatedAt: DateTime.now()));
  }

  /// Actualiza los campos editables de una cuenta por su id. Mantiene el uso de
  /// Drift (Value/Companion) dentro de la capa de datos, lejos de la UI.
  Future<void> updateAccountFields({
    required int id,
    required String name,
    required AccountType type,
    String? institutionCode,
    required int balance,
    bool gmfExempt = false,
    double? interestRateEa,
  }) async {
    await (_db.update(_db.accounts)..where((a) => a.id.equals(id))).write(
      AccountsCompanion(
        name: Value(name),
        type: Value(type),
        institutionCode: Value(institutionCode),
        balance: Value(balance),
        gmfExempt: Value(gmfExempt),
        interestRateEa: Value(interestRateEa),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Archiva una cuenta: la oculta (su saldo y sus movimientos dejan de contar)
  /// sin borrar su historial. Se puede restaurar con [unarchiveAccount].
  Future<void> archiveAccount(int id) async {
    await (_db.update(_db.accounts)..where((a) => a.id.equals(id))).write(
      AccountsCompanion(
        archived: const Value(true),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Restaura una cuenta archivada: vuelve a aparecer con su saldo y sus
  /// movimientos, tal como estaba.
  Future<void> unarchiveAccount(int id) async {
    await (_db.update(_db.accounts)..where((a) => a.id.equals(id))).write(
      AccountsCompanion(
        archived: const Value(false),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Cuántos movimientos tiene una cuenta (para advertir antes de eliminarla).
  /// Cuenta tanto donde es ORIGEN (`accountId`) como las transferencias donde es
  /// DESTINO (`toAccountId`), porque al borrarla se borran ambas. Sin esto, una
  /// cuenta que solo ha RECIBIDO transferencias (p. ej. una tarjeta que solo se
  /// ha pagado) reportaría "0 movimientos" y el aviso ocultaría su impacto.
  Future<int> transactionCount(int id) async {
    final count = _db.transactions.id.count();
    final query = _db.selectOnly(_db.transactions)
      ..addColumns([count])
      ..where(
        _db.transactions.accountId.equals(id) |
            _db.transactions.toAccountId.equals(id),
      );
    final row = await query.getSingle();
    return row.read(count) ?? 0;
  }

  /// Cuántos pagos fijos (reglas recurrentes) apuntan a una cuenta. Espejo de
  /// [transactionCount]: el diálogo de eliminar debe declarar TODO lo que se
  /// borra — las reglas se van con la cuenta por la FK NOT NULL (auditoría
  /// final L24).
  Future<int> recurringRuleCount(int id) async {
    final count = _db.recurringRules.id.count();
    final query = _db.selectOnly(_db.recurringRules)
      ..addColumns([count])
      ..where(_db.recurringRules.accountId.equals(id));
    final row = await query.getSingle();
    return row.read(count) ?? 0;
  }

  /// Borra una cuenta de forma permanente **junto con todos sus movimientos**
  /// —donde es origen o DESTINO de una transferencia—, dentro de una transacción
  /// de BD.
  ///
  /// Incluir las transferencias ENTRANTES (`toAccountId == id`) evita dejarlas
  /// huérfanas: con las foreign keys activas, borrar la cuenta pondría su
  /// `toAccountId` en NULL (regla SetNull) y quedaría una transferencia "a
  /// ninguna parte" colgando en el feed de la otra cuenta.
  ///
  /// **No se revierte el saldo de las OTRAS cuentas.** Ese saldo refleja dinero
  /// que de verdad se movió (un retiro de efectivo, el pago de una tarjeta), y se
  /// conserva igual que al archivar. Como solo se borran cuentas ya archivadas
  /// —cuyo saldo ya salió de "Tu dinero"—, alterar el saldo de una cuenta activa
  /// al borrar otra sería incorrecto y sorprendente (p. ej. borrar el banco no
  /// debe esfumar el efectivo que ya retiraste a él).
  Future<void> deleteAccount(int id) async {
    await _db.transaction(() async {
      await (_db.delete(
        _db.transactions,
      )..where((t) => t.accountId.equals(id) | t.toAccountId.equals(id))).go();
      // Las reglas recurrentes apuntan a esta cuenta con una FK NOT NULL: hay que
      // borrarlas también o el DELETE de la cuenta falla (FOREIGN KEY 787) con las
      // foreign keys activas. Una regla sin cuenta no tiene sentido (igual que sus
      // movimientos, que ya se borran arriba). Mismo trato que las transferencias.
      await (_db.delete(
        _db.recurringRules,
      )..where((r) => r.accountId.equals(id))).go();
      await (_db.delete(_db.accounts)..where((a) => a.id.equals(id))).go();
    });
  }
}
