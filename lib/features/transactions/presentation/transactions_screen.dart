import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/theme/app_colors.dart';
import 'package:guaca/features/transactions/domain/month_summary.dart';
import 'package:guaca/features/transactions/presentation/transaction_providers.dart';
import 'package:guaca/features/transactions/presentation/widgets/transaction_entry_sheet.dart';
import 'package:guaca/features/transactions/presentation/widgets/transaction_row.dart';

/// Pantalla de Movimientos: navegación por mes, resumen y lista.
class TransactionsScreen extends ConsumerWidget {
  const TransactionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(selectedMonthProvider);
    final txAsync = ref.watch(transactionsProvider);
    final summary = ref.watch(monthSummaryProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Movimientos')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => TransactionEntrySheet.show(context),
        icon: const Icon(Icons.add),
        label: const Text('Movimiento'),
      ),
      body: Column(
        children: [
          _MonthNavigator(month: month),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _SummaryBar(summary: summary),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: txAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Error: $e')),
              data: (views) {
                if (views.isEmpty) return const _EmptyState();
                return ListView.builder(
                  padding: const EdgeInsets.only(bottom: 96),
                  itemCount: views.length,
                  itemBuilder: (_, i) => TransactionRow(
                    view: views[i],
                    onTap: () =>
                        TransactionEntrySheet.show(context, existing: views[i]),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _MonthNavigator extends ConsumerWidget {
  final DateTime month;
  const _MonthNavigator({required this.month});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final label = MaterialLocalizations.of(context).formatMonthYear(month);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            onPressed: () =>
                ref.read(selectedMonthProvider.notifier).previous(),
            icon: const Icon(Icons.chevron_left),
          ),
          Text(label, style: Theme.of(context).textTheme.titleMedium),
          IconButton(
            onPressed: () => ref.read(selectedMonthProvider.notifier).next(),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }
}

class _SummaryBar extends StatelessWidget {
  final MonthSummary summary;
  const _SummaryBar({required this.summary});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final net = summary.net;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        child: Row(
          children: [
            _figure(theme, 'Ingresos', summary.income, AppColors.income),
            _figure(theme, 'Gastos', summary.expense, AppColors.expense),
            _figure(theme, 'Neto', net,
                net.isNegative ? AppColors.expense : AppColors.income),
          ],
        ),
      ),
    );
  }

  Widget _figure(ThemeData theme, String label, Money value, Color color) {
    return Expanded(
      child: Column(
        children: [
          Text(label, style: theme.textTheme.labelMedium),
          const SizedBox(height: 4),
          Text(
            value.format(),
            style: theme.textTheme.titleSmall
                ?.copyWith(fontWeight: FontWeight.bold, color: color),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.receipt_long_outlined,
                size: 64, color: theme.colorScheme.primary),
            const SizedBox(height: 16),
            Text('No hay movimientos este mes',
                style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text(
              'Toca "Movimiento" para registrar tu primer ingreso o gasto.',
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
