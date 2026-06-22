import 'package:flutter/material.dart';
import 'package:guaca/features/transactions/data/transaction_view.dart';
import 'package:guaca/features/transactions/presentation/widgets/transaction_row.dart';

/// Feed corto de los últimos movimientos en el Dashboard. Reutiliza
/// [TransactionRow] (la misma fila de la pestaña Movimientos) para que se vean
/// idénticos, y ofrece "Ver todos" para saltar a la lista completa.
class RecentTransactionsCard extends StatelessWidget {
  final List<TransactionView> recent;
  final VoidCallback onSeeAll;
  final void Function(TransactionView) onTapItem;

  const RecentTransactionsCard({
    super.key,
    required this.recent,
    required this.onSeeAll,
    required this.onTapItem,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Movimientos recientes',
                    style: theme.textTheme.titleMedium),
                if (recent.isNotEmpty)
                  TextButton(onPressed: onSeeAll, child: const Text('Ver todos')),
              ],
            ),
            if (recent.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                child: Text(
                  'Registra tu primer ingreso o gasto con el botón "Movimiento".',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                ),
              )
            else
              for (final view in recent)
                TransactionRow(view: view, onTap: () => onTapItem(view)),
          ],
        ),
      ),
    );
  }
}
