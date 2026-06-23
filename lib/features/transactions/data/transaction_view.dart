import 'package:guaca/core/database/app_database.dart';

/// Un movimiento listo para mostrar: la transacción con su categoría (puede ser
/// nula) y su "lado". El lado es una **cuenta** ([account]) o —en un gasto con
/// tarjeta— una **tarjeta de crédito** ([credit]); en una transferencia, el
/// destino es otra cuenta ([toAccount]) o —en un pago de tarjeta— una tarjeta
/// ([toCredit]). Es el resultado de un join en el repositorio.
class TransactionView {
  final Transaction transaction;
  final Category? category;

  /// La cuenta del lado del movimiento. Nula en un gasto con tarjeta (cuyo lado
  /// es [credit]).
  final Account? account;

  /// La tarjeta que **carga** un gasto con tarjeta (su lado, en vez de [account]).
  final Credit? credit;

  /// Cuenta destino de una transferencia (la que recibe). Nula para
  /// ingresos/gastos, si la cuenta destino fue borrada (FK SetNull) o si el
  /// destino es una tarjeta ([toCredit]).
  final Account? toAccount;

  /// Tarjeta destino de un pago de tarjeta (`accountId` → `toCreditId`). Nula
  /// salvo en ese caso.
  final Credit? toCredit;

  const TransactionView({
    required this.transaction,
    required this.category,
    required this.account,
    this.credit,
    this.toAccount,
    this.toCredit,
  });

  /// Nombre del "lado" del movimiento para mostrar: la cuenta o, en un gasto con
  /// tarjeta, el nombre de la tarjeta.
  String get sourceName => account?.name ?? credit?.name ?? '—';

  /// Nombre del destino de una transferencia/pago: la cuenta o la tarjeta destino.
  /// Null si el movimiento no tiene destino.
  String? get destinationName => toAccount?.name ?? toCredit?.name;

  /// El lado del movimiento es una tarjeta de crédito (un gasto con tarjeta).
  bool get isCardSource => account == null && credit != null;

  /// El destino del movimiento es una tarjeta de crédito (un pago de tarjeta).
  bool get isCardDestination => toCredit != null;
}
