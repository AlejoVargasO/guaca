import 'package:guaca/core/database/app_database.dart';

/// Un movimiento listo para mostrar: la transacción junto con su categoría
/// (puede ser nula), su cuenta y —solo en transferencias— la cuenta destino.
/// Es el resultado de un join en el repositorio.
class TransactionView {
  final Transaction transaction;
  final Category? category;
  final Account account;

  /// Cuenta destino de una transferencia (la que recibe el dinero). Nula para
  /// ingresos/gastos, o si la cuenta destino fue borrada (FK SetNull).
  final Account? toAccount;

  const TransactionView({
    required this.transaction,
    required this.category,
    required this.account,
    this.toAccount,
  });
}
