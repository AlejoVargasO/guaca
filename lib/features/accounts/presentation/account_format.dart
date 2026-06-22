import 'package:flutter/material.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';

/// Etiqueta legible e ícono para cada tipo de cuenta (datos de presentación).
extension AccountTypeX on AccountType {
  String get label => switch (this) {
        AccountType.efectivo => 'Efectivo',
        AccountType.cuentaBancaria => 'Cuenta bancaria',
        AccountType.billetera => 'Billetera',
        AccountType.tarjetaCredito => 'Tarjeta de crédito',
        AccountType.ahorro => 'Ahorros',
        AccountType.otro => 'Otro',
      };

  IconData get icon => switch (this) {
        AccountType.efectivo => Icons.payments_outlined,
        AccountType.cuentaBancaria => Icons.account_balance_outlined,
        AccountType.billetera => Icons.account_balance_wallet_outlined,
        AccountType.tarjetaCredito => Icons.credit_card_outlined,
        AccountType.ahorro => Icons.savings_outlined,
        AccountType.otro => Icons.more_horiz,
      };
}
