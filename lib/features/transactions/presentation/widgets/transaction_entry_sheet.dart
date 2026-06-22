import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/money/money_input.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';
import 'package:guaca/features/budgets/presentation/budget_providers.dart';
import 'package:guaca/features/categories/presentation/category_icons.dart';
import 'package:guaca/features/categories/presentation/category_providers.dart';
import 'package:guaca/features/transactions/data/transaction_view.dart';
import 'package:guaca/features/transactions/presentation/transaction_providers.dart';

/// Hoja inferior para **crear o editar** un movimiento (ingreso/gasto).
class TransactionEntrySheet extends ConsumerStatefulWidget {
  final TransactionView? existing;

  const TransactionEntrySheet({super.key, this.existing});

  bool get isEditing => existing != null;

  static Future<void> show(BuildContext context, {TransactionView? existing}) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => TransactionEntrySheet(existing: existing),
    );
  }

  @override
  ConsumerState<TransactionEntrySheet> createState() =>
      _TransactionEntrySheetState();
}

class _TransactionEntrySheetState extends ConsumerState<TransactionEntrySheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountController;
  late final TextEditingController _noteController;
  late TransactionType _type;
  int? _accountId;
  int? _categoryId;
  late DateTime _date;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final tx = widget.existing?.transaction;
    // Para un movimiento NUEVO, precargamos con lo último que usó el usuario
    // (tipo, cuenta y categoría) para que registrar sea casi de un toque.
    final defaults = ref.read(lastEntryDefaultsProvider);
    _amountController = TextEditingController(
      text: tx != null ? groupThousands(tx.amount) : '',
    );
    _noteController = TextEditingController(text: tx?.note ?? '');
    _type = tx?.type ?? defaults.type;
    _accountId = tx?.accountId ?? defaults.accountId;
    _categoryId = tx?.categoryId ?? (tx == null ? defaults.categoryId : null);
    _date = tx?.date ?? DateTime.now();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  int _parseAmount() => Money.tryParse(_amountController.text)?.pesos ?? 0;

  /// La cuenta a usar, **saneada** contra la lista vigente: si la recordada
  /// (default) fue archivada/borrada y ya no está, cae a la primera activa (o
  /// null si no hay ninguna). Sin esto, un id obsoleto rompía el Dropdown (assert
  /// "exactly one item") y corrompía/colgaba el guardado (hallazgo N2).
  int? _resolveAccountId(List<Account> accounts) =>
      accounts.any((a) => a.id == _accountId)
          ? _accountId
          : (accounts.isNotEmpty ? accounts.first.id : null);

  Future<void> _pickDate() async {
    final now = DateTime.now();
    // No se permiten movimientos en el futuro: moverían el saldo héroe pero
    // quedarían invisibles e inalcanzables en Movimientos (hallazgo N4).
    final initial = _date.isAfter(now) ? now : _date;
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2015),
      lastDate: now,
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _save(List<Account> accounts) async {
    if (!_formKey.currentState!.validate()) return;
    final accountId = _resolveAccountId(accounts);
    if (accountId == null) return;

    setState(() => _saving = true);
    final repo = ref.read(transactionRepositoryProvider);
    final amount = _parseAmount();
    final note =
        _noteController.text.trim().isEmpty ? null : _noteController.text.trim();

    // Camino crítico: persistir el movimiento. Si falla, dejamos el formulario
    // reutilizable (no atascado en "Guardando…") y avisamos (hallazgo N8).
    try {
      if (widget.isEditing) {
        await repo.updateTransaction(
          id: widget.existing!.transaction.id,
          type: _type,
          amount: amount,
          accountId: accountId,
          categoryId: _categoryId,
          date: _date,
          note: note,
        );
      } else {
        await repo.createTransaction(
          type: _type,
          amount: amount,
          accountId: accountId,
          categoryId: _categoryId,
          date: _date,
          note: note,
        );
        // Recuerda estas elecciones para precargar el próximo movimiento.
        ref.read(lastEntryDefaultsProvider.notifier).remember(
              type: _type,
              accountId: accountId,
              categoryId: _categoryId,
            );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('No se pudo guardar el movimiento. Inténtalo de nuevo.')),
      );
      return;
    }

    // El movimiento YA quedó guardado. El aviso de presupuesto es ACCESORIO: si
    // falla (p. ej. el plugin de notificaciones), no debe tumbar el flujo ni
    // hacer que el usuario reintente y DUPLIQUE el gasto (hallazgo N8).
    if (_type == TransactionType.expense) {
      try {
        await ref.read(budgetAlertServiceProvider).onExpenseRecorded(
              categoryId: _categoryId,
              date: _date,
            );
      } catch (_) {
        // El movimiento ya está commiteado; el aviso es secundario.
      }
    }

    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final tx = widget.existing!.transaction;
    await ref.read(transactionRepositoryProvider).deleteTransaction(tx.id);
    // Recalcula el aviso de presupuesto de esa categoría: al bajar el gasto,
    // limpia las claves de dedup para que volver a cruzar el umbral re-avise
    // (hallazgo N15). Accesorio: no debe tumbar el borrado ya hecho.
    if (tx.type == TransactionType.expense) {
      try {
        await ref.read(budgetAlertServiceProvider).onExpenseRecorded(
              categoryId: tx.categoryId,
              date: tx.date,
            );
      } catch (_) {
        // El borrado ya está commiteado; el aviso es secundario.
      }
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final activeAccounts =
        ref.watch(accountsProvider).value ?? const <Account>[];
    // Al editar el movimiento de una cuenta archivada, esa cuenta no está entre
    // las activas: la añadimos para que el desplegable no quede en blanco y el
    // guardado no reaplique el saldo sobre una cuenta invisible (hallazgo H4).
    final existingAccount = widget.existing?.account;
    final accounts = <Account>[
      ...activeAccounts,
      if (existingAccount != null &&
          !activeAccounts.any((a) => a.id == existingAccount.id))
        existingAccount,
    ];
    final categories = (_type == TransactionType.expense
            ? ref.watch(expenseCategoriesProvider)
            : ref.watch(incomeCategoriesProvider))
        .value ??
        const <Category>[];
    final selectedAccountId = _resolveAccountId(accounts);

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.isEditing ? 'Editar movimiento' : 'Nuevo movimiento',
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              SegmentedButton<TransactionType>(
                segments: const [
                  ButtonSegment(
                    value: TransactionType.expense,
                    label: Text('Gasto'),
                    icon: Icon(Icons.south_west),
                  ),
                  ButtonSegment(
                    value: TransactionType.income,
                    label: Text('Ingreso'),
                    icon: Icon(Icons.north_east),
                  ),
                ],
                selected: {_type},
                onSelectionChanged: (s) => setState(() {
                  _type = s.first;
                  _categoryId = null; // las categorías cambian según el tipo
                }),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _amountController,
                decoration: const InputDecoration(
                  labelText: 'Monto',
                  prefixText: r'$ ',
                ),
                style: theme.textTheme.headlineSmall,
                keyboardType: TextInputType.number,
                inputFormatters: [ThousandsSeparatorInputFormatter()],
                validator: (v) => validateMoney(v),
              ),
              const SizedBox(height: 12),
              if (accounts.isEmpty)
                Card(
                  color: theme.colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'Primero crea una cuenta en la pestaña Cuentas.',
                      style: TextStyle(
                        color: theme.colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                )
              else
                DropdownButtonFormField<int>(
                  initialValue: selectedAccountId,
                  decoration: const InputDecoration(labelText: 'Cuenta'),
                  items: [
                    for (final a in accounts)
                      DropdownMenuItem(
                        value: a.id,
                        child: Text(a.archived ? '${a.name} (archivada)' : a.name),
                      ),
                  ],
                  onChanged: (v) => setState(() => _accountId = v),
                ),
              const SizedBox(height: 16),
              Text('Categoría', style: theme.textTheme.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final c in categories)
                    ChoiceChip(
                      avatar: Icon(
                        categoryIcon(c.icon),
                        size: 18,
                        color: Color(c.color),
                      ),
                      label: Text(c.name),
                      selected: _categoryId == c.id,
                      onSelected: (sel) =>
                          setState(() => _categoryId = sel ? c.id : null),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text(
                  MaterialLocalizations.of(context).formatMediumDate(_date),
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _noteController,
                decoration: const InputDecoration(labelText: 'Nota (opcional)'),
                textCapitalization: TextCapitalization.sentences,
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _saving || accounts.isEmpty
                    ? null
                    : () => _save(accounts),
                child: Text(_saving ? 'Guardando…' : 'Guardar movimiento'),
              ),
              if (widget.isEditing) ...[
                const SizedBox(height: 4),
                TextButton.icon(
                  onPressed: _saving ? null : _delete,
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Eliminar movimiento'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
