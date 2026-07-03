import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/core/widgets/friendly_error_view.dart';
import 'package:guaca/features/transactions/data/transaction_view.dart';
import 'package:guaca/features/transactions/domain/month_summary.dart';
import 'package:guaca/features/transactions/presentation/transaction_providers.dart';
import 'package:guaca/features/transactions/presentation/widgets/flow_figures.dart';
import 'package:guaca/features/transactions/presentation/widgets/month_navigator.dart';
import 'package:guaca/features/transactions/presentation/widgets/transaction_entry_sheet.dart';
import 'package:guaca/features/transactions/presentation/widgets/transaction_row.dart';

/// Pantalla de Movimientos: navegación por mes, resumen, búsqueda/filtro y lista.
class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({super.key});

  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  String _query = '';
  TransactionType? _typeFilter; // null = todos
  bool _searching = false;
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  /// Aplica búsqueda por texto (categoría, cuenta, nota) y filtro por tipo.
  List<TransactionView> _filter(List<TransactionView> views) {
    final q = _query.trim().toLowerCase();
    return views.where((v) {
      if (_typeFilter != null && v.transaction.type != _typeFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      final hay = [
        v.category?.name ?? '',
        v.sourceName, // cuenta o tarjeta del movimiento
        v.destinationName ?? '', // destino de una transferencia/pago
        v.transaction.note ?? '',
      ].join(' ').toLowerCase();
      return hay.contains(q);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final month = ref.watch(selectedMonthProvider);
    final txAsync = ref.watch(transactionsProvider);
    final summary = ref.watch(monthSummaryProvider);

    return Scaffold(
      appBar: AppBar(
        title: _searching
            ? TextField(
                controller: _searchController,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: 'Buscar por categoría, cuenta o nota…',
                  border: InputBorder.none,
                ),
                onChanged: (v) => setState(() => _query = v),
              )
            : const Text('Movimientos'),
        actions: [
          IconButton(
            tooltip: _searching ? 'Cerrar búsqueda' : 'Buscar',
            icon: Icon(_searching ? Icons.close : Icons.search),
            onPressed: () => setState(() {
              _searching = !_searching;
              if (!_searching) {
                _query = '';
                _searchController.clear();
              }
            }),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'transactionsFab', // único entre las pestañas del IndexedStack
        onPressed: () => TransactionEntrySheet.show(context),
        icon: const Icon(Icons.add),
        label: const Text('Movimiento'),
      ),
      body: Column(
        children: [
          MonthNavigator(
            month: month,
            canGoNext: isBeforeCurrentMonth(month),
            onPrevious: () =>
                ref.read(selectedMonthProvider.notifier).previous(),
            onNext: () => ref.read(selectedMonthProvider.notifier).next(),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: _SummaryBar(summary: summary),
          ),
          _TypeFilterBar(
            selected: _typeFilter,
            onChanged: (t) => setState(() => _typeFilter = t),
          ),
          Expanded(
            child: txAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => const FriendlyErrorView(),
              data: (views) {
                if (views.isEmpty) return const _EmptyState();
                final filtered = _filter(views);
                if (filtered.isEmpty) return const _NoMatches();
                return ListView.builder(
                  padding: const EdgeInsets.only(bottom: 96),
                  itemCount: filtered.length,
                  itemBuilder: (_, i) => TransactionRow(
                    view: filtered[i],
                    onTap: () => TransactionEntrySheet.show(
                      context,
                      existing: filtered[i],
                    ),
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

/// Chips para filtrar el feed por tipo: Todos · Ingresos · Gastos.
class _TypeFilterBar extends StatelessWidget {
  final TransactionType? selected;
  final ValueChanged<TransactionType?> onChanged;

  const _TypeFilterBar({required this.selected, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      // Desplazable: cuatro chips (con "Transferencias") no caben en pantallas
      // angostas y un Row fijo desbordaría.
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            ChoiceChip(
              label: const Text('Todos'),
              selected: selected == null,
              onSelected: (_) => onChanged(null),
            ),
          const SizedBox(width: 8),
          ChoiceChip(
            label: const Text('Ingresos'),
            selected: selected == TransactionType.income,
            onSelected: (_) => onChanged(TransactionType.income),
          ),
          const SizedBox(width: 8),
          ChoiceChip(
            label: const Text('Gastos'),
            selected: selected == TransactionType.expense,
            onSelected: (_) => onChanged(TransactionType.expense),
          ),
          const SizedBox(width: 8),
          ChoiceChip(
            label: const Text('Transferencias'),
            selected: selected == TransactionType.transfer,
            onSelected: (_) => onChanged(TransactionType.transfer),
          ),
          ],
        ),
      ),
    );
  }
}

/// Cuando hay movimientos en el mes pero ninguno coincide con la búsqueda/filtro.
class _NoMatches extends StatelessWidget {
  const _NoMatches();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Text(
          'Ningún movimiento coincide con tu búsqueda.',
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          textAlign: TextAlign.center,
        ),
      ),
    );
  }
}

class _SummaryBar extends StatelessWidget {
  final MonthSummary summary;
  const _SummaryBar({required this.summary});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
        child: FlowFigures(summary: summary),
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
