import 'package:flutter/material.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/accounts/domain/institution.dart';
import 'package:guaca/features/accounts/presentation/account_format.dart';

/// Tarjeta que muestra una cuenta: ícono con el color de su institución, nombre,
/// tipo/banco y saldo.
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

    return Card(
      child: ListTile(
        leading: AccountAvatar(account: account),
        title: Text(account.name),
        subtitle: Text(isCard ? '$subtitle · deuda' : subtitle),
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
