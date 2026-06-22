import 'package:guaca/core/database/app_database.dart';

/// Una deuda informal con su **saldo derivado** (suma de sus movimientos). El
/// saldo no se guarda: se calcula de [InformalDebtEntries], igual que el gasto
/// de presupuestos se deriva de las transacciones.
class InformalDebtView {
  final InformalDebt debt;
  final int balance; // pesos; + = sigue debiéndose

  const InformalDebtView({required this.debt, required this.balance});
}
