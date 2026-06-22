import 'package:guaca/core/database/app_database.dart';

/// Un movimiento listo para mostrar: la transacción junto con su categoría
/// (puede ser nula) y su cuenta. Es el resultado de un join en el repositorio.
class TransactionView {
  final Transaction transaction;
  final Category? category;
  final Account account;

  const TransactionView({
    required this.transaction,
    required this.category,
    required this.account,
  });
}
