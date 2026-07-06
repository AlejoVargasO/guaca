import 'package:flutter/material.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/accounts/domain/account_yield.dart';
import 'package:guaca/features/accounts/domain/institution.dart';
import 'package:guaca/features/accounts/presentation/account_format.dart';
import 'package:guaca/features/debts/presentation/debt_format.dart'
    show formatEa;

/// Tarjeta que muestra una cuenta: ícono con el color de su institución, nombre,
/// tipo/banco, saldo y — si rinde — la proyección mensual del rendimiento.
class AccountCard extends StatelessWidget {
  final Account account;
  final VoidCallback? onTap;

  const AccountCard({super.key, required this.account, this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final institution = institutionByCode(account.institutionCode);
    final isCard = account.type == AccountType.tarjetaCredito;
    // La tarjeta de crédito es un pasivo: se muestra como lo que debes (negativo).
    final balance = Money(signedBalance(account));
    final subtitle = institution?.name ?? account.type.label;
    // Rendimiento mensual proyectado (cuentas que rinden: Nu, CDTs). Solo se
    // muestra con tasa capturada y saldo positivo — es informativo.
    final ea = account.interestRateEa;
    final yieldPerMonth = ea == null
        ? 0
        : projectedMonthlyYield(balance: account.balance, ea: ea);
    final yieldLine = yieldPerMonth > 0
        ? 'Rinde ${formatEa(ea!)} · ~${Money(yieldPerMonth).format()}/mes'
        : null;

    return Card(
      child: ListTile(
        leading: AccountAvatar(account: account),
        title: Text(account.name),
        subtitle: Text(
          [
            isCard ? '$subtitle · deuda' : subtitle,
            ?yieldLine,
          ].join('\n'),
        ),
        isThreeLine: yieldLine != null,
        trailing: Text(
          balance.format(),
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
            color: balance.isNegative ? theme.colorScheme.error : null,
          ),
        ),
        onTap: onTap,
      ),
    );
  }
}
