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

  /// Archiva una cuenta: la oculta sin borrar su historial.
  Future<void> archiveAccount(int id) async {
    await (_db.update(_db.accounts)..where((a) => a.id.equals(id))).write(
      AccountsCompanion(
        archived: const Value(true),
        updatedAt: Value(DateTime.now()),
      ),
    );
  }

  /// Borra una cuenta de forma permanente.
  Future<void> deleteAccount(int id) async {
    await (_db.delete(_db.accounts)..where((a) => a.id.equals(id))).go();
  }
}
