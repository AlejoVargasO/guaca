import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';
import 'package:guaca/features/budgets/presentation/budget_providers.dart';
import 'package:guaca/features/debts/domain/installment_plan.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:guaca/features/reports/domain/bucket_breakdown.dart';
import 'package:guaca/features/reports/presentation/reports_providers.dart';
import 'package:guaca/features/transactions/presentation/transaction_providers.dart';

/// Sección "Compras a cuotas" de una tarjeta: una fila por plan activo con su
/// progreso, cuota, pendiente y la próxima cuota, más las acciones "Registrar
/// cuota" (paga la próxima desde una cuenta) y "Eliminar". (N36/N37 Etapa 3.)
class InstallmentPlansSection extends ConsumerWidget {
  final List<InstallmentPurchase> plans; // activos, ya filtrados por el tile

  const InstallmentPlansSection({super.key, required this.plans});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(height: 24),
        Text(
          'Compras a cuotas',
          style: theme.textTheme.labelLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        for (final p in plans) _PlanRow(plan: p),
      ],
    );
  }
}

class _PlanRow extends ConsumerWidget {
  final InstallmentPurchase plan;
  const _PlanRow({required this.plan});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final paid = plan.installmentsPaid;
    final total = plan.installments;
    final cuota = installmentAmount(plan);
    final pendiente = remainingBalance(plan);
    // El monto EXACTO de la próxima cuota (la última difiere por el residuo): es lo
    // que se cobra al "Registrar cuota", así que la fila lo muestra para no
    // contradecir el diálogo.
    final proxima = nextInstallmentAmount(plan);
    final due = nextDueDate(plan);

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  plan.description,
                  style: theme.textTheme.titleSmall,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text('$paid/$total cuotas', style: muted),
              PopupMenuButton<String>(
                tooltip: 'Acciones de la compra',
                onSelected: (v) => _onAction(context, ref, v),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'cuota', child: Text('Registrar cuota')),
                  PopupMenuItem(value: 'delete', child: Text('Eliminar')),
                ],
              ),
            ],
          ),
          const SizedBox(height: 2),
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: LinearProgressIndicator(
              value: total == 0 ? 0 : paid / total,
              minHeight: 6,
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Cuota ${cuota.format()}/mes · pendiente ${pendiente.format()} · '
            'próxima ${proxima.format()} el '
            '${MaterialLocalizations.of(context).formatMediumDate(due)}',
            style: muted,
          ),
        ],
      ),
    );
  }

  Future<void> _onAction(
    BuildContext context,
    WidgetRef ref,
    String action,
  ) async {
    if (action == 'cuota') {
      await _registerCuota(context, ref);
    } else if (action == 'delete') {
      await _deletePlan(context, ref);
    }
  }

  Future<void> _registerCuota(BuildContext context, WidgetRef ref) async {
    final accounts = ref.read(accountsProvider).value ?? const <Account>[];
    if (accounts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Primero crea una cuenta para pagar la cuota.'),
        ),
      );
      return;
    }
    final amount = nextInstallmentAmount(plan).pesos;
    final accountId = await showDialog<int>(
      context: context,
      builder: (_) =>
          _CuotaDialog(plan: plan, accounts: accounts, amount: amount),
    );
    if (accountId == null) return;
    final date = DateTime.now();
    try {
      await ref
          .read(transactionRepositoryProvider)
          .createTransaction(
            type: TransactionType.expense,
            amount: amount,
            accountId: accountId,
            categoryId: plan.categoryId,
            installmentPurchaseId: plan.id,
            date: date,
          );
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No se pudo registrar la cuota. Inténtalo de nuevo.'),
          ),
        );
      }
      return;
    }
    // La cuota es un gasto categorizado que cuenta en el presupuesto: dispara
    // el aviso como cualquier gasto (auditoría final M11). Accesorio: un fallo
    // del aviso no toca la cuota ya commiteada.
    try {
      await ref
          .read(budgetAlertServiceProvider)
          .onExpenseRecorded(
            categoryId: plan.categoryId,
            date: date,
            monthlyIncome: ref.read(monthlyIncomeProvider).amount,
            preset:
                ref.read(bucketPresetProvider).value ??
                BucketPreset.fiftyThirtyTwenty,
          );
    } catch (_) {}
  }

  Future<void> _deletePlan(BuildContext context, WidgetRef ref) async {
    final pendiente = remainingBalance(plan);
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('¿Eliminar la compra a cuotas?'),
        content: Text(
          'Se borrará "${plan.description}". Las cuotas ya registradas quedan '
          'como gastos normales. ${pendiente.isPositive ? 'El pendiente '
                    '(${pendiente.format()}) dejará de contar como deuda: tu '
                    'patrimonio subirá. ' : ''}Esta acción no se puede deshacer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok ?? false) {
      await ref.read(installmentRepositoryProvider).deletePlan(plan.id);
    }
  }
}

/// Diálogo para registrar una cuota: elige la cuenta de origen; el monto es fijo
/// (la próxima cuota del calendario). Dueño de nada mutable salvo la cuenta.
class _CuotaDialog extends StatefulWidget {
  final InstallmentPurchase plan;
  final List<Account> accounts;
  final int amount;
  const _CuotaDialog({
    required this.plan,
    required this.accounts,
    required this.amount,
  });

  @override
  State<_CuotaDialog> createState() => _CuotaDialogState();
}

class _CuotaDialogState extends State<_CuotaDialog> {
  late int _accountId;

  @override
  void initState() {
    super.initState();
    _accountId = widget.accounts.first.id;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text('Cuota de ${widget.plan.description}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Cuota: ${Money(widget.amount).format()}',
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            initialValue: _accountId,
            decoration: const InputDecoration(labelText: 'Pagar desde'),
            items: [
              for (final a in widget.accounts)
                DropdownMenuItem(
                  value: a.id,
                  child: Text('${a.name} · ${Money(a.balance).format()}'),
                ),
            ],
            onChanged: (v) => setState(() => _accountId = v ?? _accountId),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(_accountId),
          child: const Text('Registrar'),
        ),
      ],
    );
  }
}
