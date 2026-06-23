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

    // Transferencia: ni ingreso ni gasto → fila NEUTRA, sin signo ni color de
    // flujo. Muestra "Banco → Efectivo" para leer de un vistazo de dónde a dónde.
    if (tx.type == TransactionType.transfer) {
      final destino = view.toAccount?.name ?? 'otra cuenta';
      final parts = <String>['${view.account.name} → $destino'];
      if (tx.note != null && tx.note!.trim().isNotEmpty) {
        parts.add(tx.note!.trim());
      }
      final neutral = theme.colorScheme.onSurfaceVariant;
      return ListTile(
        leading: CircleAvatar(
          backgroundColor: neutral.withValues(alpha: 0.15),
          child: Icon(Icons.swap_horiz, color: neutral),
        ),
        title: const Text('Transferencia'),
        subtitle: Text(parts.join(' · ')),
        trailing: Text(
          Money(tx.amount).format(),
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.bold,
            color: theme.colorScheme.onSurface,
          ),
        ),
        onTap: onTap,
      );
    }

    final isIncome = tx.type == TransactionType.income;
    final category = view.category;
    final color =
        category != null ? Color(category.color) : theme.colorScheme.outline;
    final icon =
        category != null ? categoryIcon(category.icon) : Icons.help_outline;

    final parts = <String>[view.account.name];
    // Pago a un tercero (S4): a quién se le pagó, antes de la nota.
    if (tx.recipientName != null && tx.recipientName!.trim().isNotEmpty) {
      parts.add('→ ${tx.recipientName!.trim()}');
    }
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
