import 'package:flutter/material.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/theme/app_colors.dart';
import 'package:guaca/features/categories/presentation/category_icons.dart';
import 'package:guaca/features/transactions/data/transaction_view.dart';

/// Fila de un movimiento: ícono de categoría, nombre, cuenta/nota y monto con
/// signo y color (verde ingreso, rojo gasto).
class TransactionRow extends StatelessWidget {
  final TransactionView view;
  final VoidCallback? onTap;

  const TransactionRow({super.key, required this.view, this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tx = view.transaction;
    final isIncome = tx.type == TransactionType.income;
    final category = view.category;
    final color =
        category != null ? Color(category.color) : theme.colorScheme.outline;
    final icon =
        category != null ? categoryIcon(category.icon) : Icons.help_outline;

    final parts = <String>[view.account.name];
    if (tx.note != null && tx.note!.trim().isNotEmpty) {
      parts.add(tx.note!.trim());
    }

    // Color sensible al brillo (contraste AA en modo oscuro). Hallazgo N16.
    final amountColor = isIncome
        ? AppColors.incomeFor(theme.brightness)
        : AppColors.expenseFor(theme.brightness);
    final sign = isIncome ? '+' : '−';

    return ListTile(
      leading: CircleAvatar(
        backgroundColor: color.withValues(alpha: 0.15),
        child: Icon(icon, color: color),
      ),
      title: Text(category?.name ?? 'Sin categoría'),
      subtitle: Text(parts.join(' · ')),
      trailing: Text(
        '$sign ${Money(tx.amount).format()}',
        style: theme.textTheme.titleMedium
            ?.copyWith(fontWeight: FontWeight.bold, color: amountColor),
      ),
      onTap: onTap,
    );
  }
}
