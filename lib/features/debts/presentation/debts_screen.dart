import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/money/money_input.dart';
import 'package:guaca/core/widgets/friendly_error_view.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';
import 'package:guaca/features/debts/data/informal_debt_view.dart';
import 'package:guaca/features/debts/presentation/credit_payments_screen.dart';
import 'package:guaca/features/debts/presentation/debt_format.dart';
import 'package:guaca/features/debts/presentation/debt_history_screen.dart';
import 'package:guaca/features/debts/presentation/debt_plan_screen.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:guaca/features/debts/presentation/widgets/credit_form_sheet.dart';
import 'package:guaca/features/debts/presentation/widgets/credit_tile.dart';
import 'package:guaca/features/debts/presentation/widgets/installment_purchase_form_sheet.dart';
import 'package:guaca/features/debts/presentation/widgets/informal_debt_form_sheet.dart';
import 'package:guaca/features/debts/presentation/widgets/informal_debt_tile.dart';
import 'package:guaca/features/transactions/presentation/transaction_providers.dart';

/// Pantalla de Deudas (el diferenciador): créditos formales (con la trampa del
/// pago mínimo) y deudas informales (gota a gota / fiado / familiares).
class DebtsScreen extends ConsumerWidget {
  const DebtsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final creditsAsync = ref.watch(creditsProvider);
    final informalAsync = ref.watch(informalDebtsProvider);
    final usuraConsumo = ref.watch(usuraConsumoProvider).value;
    final usuraBajoMonto = ref.watch(usuraBajoMontoProvider).value;

    final loading = creditsAsync.isLoading || informalAsync.isLoading;
    final error = creditsAsync.hasError || informalAsync.hasError;
    final credits = creditsAsync.value ?? const <Credit>[];
    final informal = informalAsync.value ?? const <InformalDebtView>[];

    final hasOwedDebts = ref.watch(planDebtsProvider).isNotEmpty;
    final hasHistory = ref.watch(hasSettledDebtsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Deudas'),
        actions: [
          if (hasHistory)
            IconButton(
              tooltip: 'Deudas saldadas',
              icon: const Icon(Icons.history),
              onPressed: () => DebtHistoryScreen.open(context),
            ),
          if (hasOwedDebts)
            TextButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const DebtPlanScreen()),
              ),
              icon: const Icon(Icons.insights_outlined),
              label: const Text('Plan'),
            ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'debtsFab', // único entre las pestañas del IndexedStack
        onPressed: () => _showAddChooser(context),
        icon: const Icon(Icons.add),
        label: const Text('Deuda'),
      ),
      body: Builder(
        builder: (context) {
          if (loading) {
            return const Center(child: CircularProgressIndicator());
          }
          if (error) return const FriendlyErrorView();
          if (credits.isEmpty && informal.isEmpty) return const _EmptyState();

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
            children: [
              if (credits.isNotEmpty) ...[
                const _SectionHeader('Créditos formales'),
                for (final c in credits)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: CreditTile(
                      credit: c,
                      usura: usuraCeilingFor(
                        c,
                        consumo: usuraConsumo,
                        bajoMonto: usuraBajoMonto,
                      ),
                      onTap: () => _creditActions(context, ref, c),
                    ),
                  ),
              ],
              if (informal.isNotEmpty) ...[
                const _SectionHeader('Deudas informales'),
                for (final v in informal)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: InformalDebtTile(
                      view: v,
                      usura: usuraConsumo,
                      onTap: () => _informalActions(context, ref, v),
                    ),
                  ),
              ],
            ],
          );
        },
      ),
    );
  }

  void _showAddChooser(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.credit_card),
              title: const Text('Crédito formal'),
              subtitle: const Text('Tarjeta de crédito o préstamo'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                CreditFormSheet.show(context);
              },
            ),
            ListTile(
              leading: const Icon(Icons.handshake_outlined),
              title: const Text('Deuda informal'),
              subtitle: const Text('Gota a gota, fiado o préstamo familiar'),
              onTap: () {
                Navigator.of(sheetContext).pop();
                InformalDebtFormSheet.show(context);
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _creditActions(
    BuildContext context,
    WidgetRef ref,
    Credit credit,
  ) async {
    final isCard = credit.type == CreditType.creditCard;
    final action = await _pickAction(context, [
      ('editar', Icons.edit_outlined, 'Editar'),
      // Comprar a cuotas (MSI / diferido) solo aplica a tarjetas (N36/N37 E3).
      if (isCard) ('cuotas', Icons.event_repeat, 'Comprar a cuotas'),
      ('abono', Icons.payments_outlined, 'Registrar abono'),
      ('pagos', Icons.receipt_long_outlined, 'Ver pagos'),
      ('saldo', Icons.tune, 'Editar saldo'),
      ('delete', Icons.delete_outline, 'Eliminar'),
    ]);
    if (action == null || !context.mounted) return;
    final repo = ref.read(creditRepositoryProvider);
    if (action == 'editar') {
      await CreditFormSheet.show(context, credit: credit);
    } else if (action == 'cuotas') {
      await InstallmentPurchaseFormSheet.show(
        context,
        creditId: credit.id,
        cardName: credit.name,
      );
    } else if (action == 'abono') {
      final accounts = ref.read(accountsProvider).value ?? const <Account>[];
      if (accounts.isEmpty) {
        // Sin cuentas: registramos el abono directo (sin movimiento de origen),
        // como antes. El usuario aún no tiene de dónde pagar en la app.
        final amount = await _promptAmount(
          context,
          'Abono a ${credit.name}',
          max: credit.currentBalance,
        );
        if (amount != null && amount > 0) {
          final pay = amount > credit.currentBalance
              ? credit.currentBalance
              : amount;
          await repo.registerPayment(credit.id, pay);
        }
      } else {
        // Con cuentas: el abono SALE de una cuenta y deja movimiento (transfer →
        // toCreditId), que baja el banco y la deuda a la vez (cierra S11). El
        // repositorio capa la deuda a 0; aquí además la limitamos al saldo para
        // no descontar de la cuenta más de lo que se debe.
        final result = await _promptCardPayment(context, credit, accounts);
        if (result != null) {
          final (accountId, amount) = result;
          final pay = amount > credit.currentBalance
              ? credit.currentBalance
              : amount;
          if (pay > 0) {
            await ref
                .read(transactionRepositoryProvider)
                .createTransfer(
                  amount: pay,
                  fromAccountId: accountId,
                  toCreditId: credit.id,
                  date: DateTime.now(),
                );
          }
        }
      }
    } else if (action == 'pagos') {
      await CreditPaymentsScreen.open(context, credit);
    } else if (action == 'saldo') {
      final amount = await _promptAmount(
        context,
        'Nuevo saldo de ${credit.name}',
        initial: credit.currentBalance,
      );
      if (amount != null && amount >= 0) {
        await repo.updateBalance(credit.id, amount);
      }
    } else if (action == 'delete') {
      if (await _confirmDelete(context, credit.name)) {
        try {
          await repo.deleteCredit(credit);
        } on StateError catch (e) {
          // Una tarjeta con movimientos o con compras a cuotas no se borra (FK
          // RESTRICT): avisamos con el motivo real (el mensaje del StateError
          // distingue "tiene movimientos" de "tiene compras a cuotas") en vez de
          // dejar caer la excepción cruda y crashear la app.
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  'No se puede eliminar: ${e.message}. Salda o termina '
                  'la deuda para archivarla.',
                ),
              ),
            );
          }
        }
      }
    }
  }

  Future<void> _informalActions(
    BuildContext context,
    WidgetRef ref,
    InformalDebtView view,
  ) async {
    final action = await _pickAction(context, [
      ('editar', Icons.edit_outlined, 'Editar'),
      ('abono', Icons.payments_outlined, 'Registrar abono'),
      ('aumentar', Icons.add, 'Aumentar deuda'),
      ('ajustar', Icons.tune, 'Ajustar saldo'),
      ('settle', Icons.check_circle_outline, 'Marcar como saldada'),
      ('delete', Icons.delete_outline, 'Eliminar'),
    ]);
    if (action == null || !context.mounted) return;
    final repo = ref.read(informalDebtRepositoryProvider);
    final id = view.debt.id;
    if (action == 'editar') {
      await InformalDebtFormSheet.show(context, debt: view.debt);
    } else if (action == 'abono') {
      final amount = await _promptAmount(context, 'Abono', max: view.balance);
      if (amount != null && amount > 0) {
        // Capa el abono al saldo: no deja saldo negativo con encabezado confuso.
        final pay = amount > view.balance ? view.balance : amount;
        // No registrar un movimiento de $0 (p. ej. abono sobre saldo ya en 0,
        // que ensuciaría el historial y el respaldo). Hallazgo N27.
        if (pay > 0) await repo.addEntry(debtId: id, amount: -pay);
      }
    } else if (action == 'ajustar') {
      // Corrige el saldo a un valor objetivo con un movimiento de ajuste, dando
      // paridad con la edición de saldo de los créditos (un abono mal tecleado
      // ya no obliga a borrar y recrear la deuda). Hallazgo N24.
      final target = await _promptAmount(
        context,
        'Saldo correcto',
        initial: view.balance,
      );
      if (target != null && target >= 0) {
        final delta = target - view.balance;
        if (delta != 0) await repo.addEntry(debtId: id, amount: delta);
      }
    } else if (action == 'aumentar') {
      final amount = await _promptAmount(context, 'Aumentar deuda');
      if (amount != null && amount > 0) {
        await repo.addEntry(debtId: id, amount: amount);
      }
    } else if (action == 'settle') {
      final ok = await _confirmSettle(context, view.debt.personName);
      if (ok) await repo.settle(id);
    } else if (action == 'delete') {
      if (await _confirmDelete(context, view.debt.personName)) {
        await repo.deleteDebt(id);
      }
    }
  }

  /// Confirmación antes de marcar una deuda como saldada (es reversible desde
  /// "Deudas saldadas", pero un toque accidental no debería ocultarla).
  Future<bool> _confirmSettle(BuildContext context, String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('¿Marcar como saldada?'),
        content: Text(
          '"$name" pasará a "Deudas saldadas". Puedes reabrirla luego si '
          'hace falta.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Saldada'),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  /// Pide confirmación antes de un borrado irreversible.
  Future<bool> _confirmDelete(BuildContext context, String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('¿Eliminar?'),
        content: Text(
          'Se borrará "$name" y su historial. Esta acción no se puede deshacer.',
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
    return ok ?? false;
  }

  /// Muestra una lista de acciones y devuelve la clave elegida.
  Future<String?> _pickAction(
    BuildContext context,
    List<(String, IconData, String)> options,
  ) {
    return showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final (key, icon, label) in options)
              ListTile(
                leading: Icon(icon),
                title: Text(label),
                onTap: () => Navigator.of(sheetContext).pop(key),
              ),
          ],
        ),
      ),
    );
  }

  /// Pide un monto en pesos con un diálogo simple. [initial] precarga un valor;
  /// [max] muestra una pista del saldo (p. ej. para un abono).
  Future<int?> _promptAmount(
    BuildContext context,
    String title, {
    int? initial,
    int? max,
  }) {
    return showDialog<int>(
      context: context,
      builder: (_) =>
          _AmountPromptDialog(title: title, initial: initial, max: max),
    );
  }

  /// Pide la cuenta de origen y el monto para abonar a un crédito DESDE una
  /// cuenta. Devuelve (cuentaId, monto) o null si se cancela.
  Future<(int, int)?> _promptCardPayment(
    BuildContext context,
    Credit credit,
    List<Account> accounts,
  ) {
    return showDialog<(int, int)>(
      context: context,
      builder: (_) => _CardPaymentDialog(credit: credit, accounts: accounts),
    );
  }
}

/// Diálogo de monto que es **dueño** de su controller y lo libera en dispose (la
/// forma segura; liberarlo a mano tras cerrar corrompe el árbol). Antes el
/// controller se creaba inline en el builder y nunca se liberaba (fuga N47).
class _AmountPromptDialog extends StatefulWidget {
  final String title;
  final int? initial;
  final int? max;
  const _AmountPromptDialog({required this.title, this.initial, this.max});

  @override
  State<_AmountPromptDialog> createState() => _AmountPromptDialogState();
}

class _AmountPromptDialogState extends State<_AmountPromptDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.initial != null ? groupThousands(widget.initial!) : '',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(
          prefixText: r'$ ',
          labelText: 'Monto',
          helperText: widget.max != null
              ? 'Saldo: ${Money(widget.max!).format()}'
              : null,
        ),
        keyboardType: TextInputType.number,
        inputFormatters: [ThousandsSeparatorInputFormatter()],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(
            context,
          ).pop(Money.tryParse(_controller.text)?.pesos),
          child: const Text('Aceptar'),
        ),
      ],
    );
  }
}

/// Diálogo para abonar a un crédito desde una cuenta: elige la cuenta de origen y
/// el monto. Dueño de su controller (lo libera en dispose, la forma segura).
class _CardPaymentDialog extends StatefulWidget {
  final Credit credit;
  final List<Account> accounts;
  const _CardPaymentDialog({required this.credit, required this.accounts});

  @override
  State<_CardPaymentDialog> createState() => _CardPaymentDialogState();
}

class _CardPaymentDialogState extends State<_CardPaymentDialog> {
  late final TextEditingController _controller;
  late int _accountId;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController();
    _accountId = widget.accounts.first.id;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('Abono a ${widget.credit.name}'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DropdownButtonFormField<int>(
            initialValue: _accountId,
            decoration: const InputDecoration(labelText: 'Pagar desde'),
            items: [
              // Muestra el saldo de cada cuenta para saber de cuál sale el dinero.
              for (final a in widget.accounts)
                DropdownMenuItem(
                  value: a.id,
                  child: Text('${a.name} · ${Money(a.balance).format()}'),
                ),
            ],
            onChanged: (v) => setState(() => _accountId = v ?? _accountId),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            autofocus: true,
            decoration: InputDecoration(
              prefixText: r'$ ',
              labelText: 'Monto',
              // La DEUDA de la tarjeta (cuánto se debe), no el saldo de la cuenta.
              helperText:
                  'Deuda: ${Money(widget.credit.currentBalance).format()}',
            ),
            keyboardType: TextInputType.number,
            inputFormatters: [ThousandsSeparatorInputFormatter()],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () {
            final amount = Money.tryParse(_controller.text)?.pesos;
            if (amount == null) {
              Navigator.of(context).pop();
            } else {
              Navigator.of(context).pop((_accountId, amount));
            }
          },
          child: const Text('Registrar'),
        ),
      ],
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;
  const _SectionHeader(this.title);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 8, 4, 8),
      child: Text(title, style: Theme.of(context).textTheme.titleMedium),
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
            Icon(
              Icons.savings_outlined,
              size: 64,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              'Sin deudas registradas',
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Registra tus tarjetas, préstamos y deudas informales (gota a gota, '
              'fiado, familiares) para ver su costo real y un plan para salir.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
