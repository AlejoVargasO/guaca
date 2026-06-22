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
    return (_db.select(_db.accounts)
          ..orderBy([(a) => OrderingTerm.desc(a.createdAt)]))
        .watch();
  }

  /// Crea una cuenta nueva y devuelve su id.
  Future<int> createAccount({
    required String name,
    required AccountType type,
    String? institutionCode,
    required int balance,
  }) {
    return _db.into(_db.accounts).insert(
          AccountsCompanion.insert(
            name: name,
            type: type,
            institutionCode: Value(institutionCode),
            balance: Value(balance),
          ),
        );
  }

  /// Reemplaza una cuenta existente (para editar nombre, saldo, etc.).
  Future<bool> updateAccount(Account account) {
    return _db.update(_db.accounts).replace(
          account.copyWith(updatedAt: DateTime.now()),
        );
  }

  /// Actualiza los campos editables de una cuenta por su id. Mantiene el uso de
  /// Drift (Value/Companion) dentro de la capa de datos, lejos de la UI.
  Future<void> updateAccountFields({
    required int id,
    required String name,
    required AccountType type,
    String? institutionCode,
    required int balance,
  }) async {
    await (_db.update(_db.accounts)..where((a) => a.id.equals(id))).write(
      AccountsCompanion(
        name: Value(name),
        type: Value(type),
        institutionCode: Value(institutionCode),
        balance: Value(balance),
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
  Future<int> transactionCount(int id) async {
    final count = _db.transactions.id.count();
    final query = _db.selectOnly(_db.transactions)
      ..addColumns([count])
      ..where(_db.transactions.accountId.equals(id));
    final row = await query.getSingle();
    return row.read(count) ?? 0;
  }

  /// Borra una cuenta de forma permanente **junto con sus movimientos**, todo
  /// dentro de una transacción de BD. Sin esto, los movimientos quedarían
  /// huérfanos (SQLite tiene las foreign keys apagadas) apuntando a una cuenta
  /// inexistente y desaparecerían del feed sin rastro.
  Future<void> deleteAccount(int id) async {
    await _db.transaction(() async {
      await (_db.delete(_db.transactions)..where((t) => t.accountId.equals(id)))
          .go();
      await (_db.delete(_db.accounts)..where((a) => a.id.equals(id))).go();
    });
  }
}
