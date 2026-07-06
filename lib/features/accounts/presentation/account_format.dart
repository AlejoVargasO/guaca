import 'package:flutter/material.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/features/accounts/domain/institution.dart';

/// Etiqueta legible e ícono para cada tipo de cuenta (datos de presentación).
extension AccountTypeX on AccountType {
  String get label => switch (this) {
    AccountType.efectivo => 'Efectivo',
    AccountType.cuentaBancaria => 'Cuenta bancaria',
    AccountType.billetera => 'Billetera',
    AccountType.tarjetaCredito => 'Tarjeta de crédito',
    AccountType.ahorro => 'Ahorros',
    AccountType.cdt => 'CDT / inversión',
    AccountType.otro => 'Otro',
  };

  IconData get icon => switch (this) {
    AccountType.efectivo => Icons.payments_outlined,
    AccountType.cuentaBancaria => Icons.account_balance_outlined,
    AccountType.billetera => Icons.account_balance_wallet_outlined,
    AccountType.tarjetaCredito => Icons.credit_card_outlined,
    AccountType.ahorro => Icons.savings_outlined,
    AccountType.cdt => Icons.trending_up,
    AccountType.otro => Icons.more_horiz,
  };
}

/// Color de acento de una cuenta: el de su institución del catálogo, o el color
/// primario del tema si no tiene institución (efectivo, "otro"). Centralizado
/// para que la tarjeta de cuenta y el resumen del Dashboard no lo dupliquen.
Color accountAccent(Account account, ColorScheme scheme) =>
    institutionByCode(account.institutionCode)?.color ?? scheme.primary;

/// Saldo de una cuenta **con su signo correcto para el patrimonio**.
///
/// Una tarjeta de crédito es un **pasivo**: el saldo que el usuario registra es
/// lo que DEBE, así que resta de "Tu dinero". El resto de cuentas son activos y
/// suman tal cual. Centralizar esto evita que el total infle la deuda como si
/// fuera plata (era un hallazgo HIGH de la auditoría).
///
/// Frontera de modelado (N36/N37): "Tu dinero" = patrimonio neto de las
/// **cuentas**; "Tus deudas"/DTI = motor de salida de deudas, que opera sobre
/// los **créditos** (entidad Credit), NO sobre las cuentas tipo tarjeta. Son
/// vistas con propósitos distintos. Una tarjeta-cuenta resta del patrimonio
/// pero no entra al DTI; y registrar la misma tarjeta como cuenta Y como Credit
/// la contaría dos veces. Unificar ambas representaciones (o prohibir la
/// cuenta-tarjeta) es una decisión de producto pendiente.
int signedBalance(Account account) => account.type == AccountType.tarjetaCredito
    ? -account.balance
    : account.balance;

/// Avatar redondo de una cuenta: el ícono de su tipo sobre un círculo tenue del
/// color de acento. Reutilizado donde se muestre una cuenta en una lista, para
/// que la decisión visual de "cómo se ve una cuenta" viva en un solo sitio.
class AccountAvatar extends StatelessWidget {
  final Account account;
  final double radius;
  final double iconSize;

  const AccountAvatar({
    super.key,
    required this.account,
    this.radius = 20,
    this.iconSize = 24,
  });

  @override
  Widget build(BuildContext context) {
    final accent = accountAccent(account, Theme.of(context).colorScheme);
    return CircleAvatar(
      radius: radius,
      backgroundColor: accent.withValues(alpha: 0.15),
      child: Icon(account.type.icon, size: iconSize, color: accent),
    );
  }
}
