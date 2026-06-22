import 'package:flutter/material.dart';
import 'package:guaca/core/database/app_database.dart';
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
    final accent = institution?.color ?? theme.colorScheme.primary;
    final balance = Money(account.balance);

    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: accent.withValues(alpha: 0.15),
          child: Icon(account.type.icon, color: accent),
        ),
        title: Text(account.name),
        subtitle: Text(institution?.name ?? account.type.label),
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
