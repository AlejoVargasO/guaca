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
  late final TextEditingController _recipientController;
  late TransactionType _type;
  int? _accountId;
  int? _toAccountId; // cuenta destino, solo para transferencias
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
    _recipientController =
        TextEditingController(text: tx?.recipientName ?? '');
    _type = tx?.type ?? defaults.type;
    _accountId = tx?.accountId ?? defaults.accountId;
    _toAccountId = tx?.toAccountId;
    _categoryId = tx?.categoryId ?? (tx == null ? defaults.categoryId : null);
    _date = tx?.date ?? DateTime.now();
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    _recipientController.dispose();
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

  /// La cuenta destino saneada para una transferencia: la recordada si sigue
  /// siendo válida y **distinta del origen** [fromId]; si no, la primera cuenta
  /// que no sea el origen (o null si no hay otra). Así el destino nunca queda en
  /// blanco ni igual al origen, y el valor del Dropdown siempre está en sus ítems.
  int? _resolveToAccountId(List<Account> accounts, int? fromId) {
    if (_toAccountId != null &&
        _toAccountId != fromId &&
        accounts.any((a) => a.id == _toAccountId)) {
      return _toAccountId;
    }
    final others = accounts.where((a) => a.id != fromId);
    return others.isEmpty ? null : others.first.id;
  }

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

    final isTransfer = _type == TransactionType.transfer;
    // Destino saneado (siempre distinto del origen); para ingreso/gasto es null.
    final toAccountId =
        isTransfer ? _resolveToAccountId(accounts, accountId) : null;
    if (isTransfer && toAccountId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content:
                Text('Necesitas otra cuenta de destino para la transferencia.')),
      );
      return;
    }

    setState(() => _saving = true);
    final repo = ref.read(transactionRepositoryProvider);
    final amount = _parseAmount();
    final note =
        _noteController.text.trim().isEmpty ? null : _noteController.text.trim();
    // Destinatario: solo decora un GASTO a un tercero (no es transferencia).
    final recipientName = (_type == TransactionType.expense &&
            _recipientController.text.trim().isNotEmpty)
        ? _recipientController.text.trim()
        : null;

    // Camino crítico: persistir el movimiento. Si falla, dejamos el formulario
    // reutilizable (no atascado en "Guardando…") y avisamos (hallazgo N8).
    try {
      if (widget.isEditing) {
        await repo.updateTransaction(
          id: widget.existing!.transaction.id,
          type: _type,
          amount: amount,
          accountId: accountId,
          toAccountId: toAccountId,
          // Una transferencia no lleva categoría.
          categoryId: isTransfer ? null : _categoryId,
          date: _date,
          note: note,
          recipientName: recipientName,
        );
      } else if (isTransfer) {
        await repo.createTransfer(
          amount: amount,
          fromAccountId: accountId,
          toAccountId: toAccountId!,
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
          recipientName: recipientName,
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
    //
    // Recalcula la categoría NUEVA si el movimiento es un gasto, y —al editar—
    // también la categoría ORIGINAL si ANTES era gasto, aunque ahora sea
    // transferencia/ingreso o haya cambiado de categoría: así baja el gastado y
    // se limpian las claves de dedup para que un futuro cruce del umbral vuelva
    // a avisar (hallazgo N15, igual que al borrar).
    final oldTx = widget.existing?.transaction;
    final alerts = ref.read(budgetAlertServiceProvider);
    try {
      if (_type == TransactionType.expense) {
        await alerts.onExpenseRecorded(categoryId: _categoryId, date: _date);
      }
      if (oldTx != null && oldTx.type == TransactionType.expense) {
        await alerts.onExpenseRecorded(
            categoryId: oldTx.categoryId, date: oldTx.date);
      }
    } catch (_) {
      // El movimiento ya está commiteado; el aviso es secundario.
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
    final isTransfer = _type == TransactionType.transfer;
    final selectedToAccountId =
        isTransfer ? _resolveToAccountId(accounts, selectedAccountId) : null;
    // Para transferir hacen falta dos cuentas; con una sola no se puede.
    final transferNeedsMore = isTransfer && accounts.length < 2;
    final canSave = accounts.isNotEmpty && !transferNeedsMore;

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
                isTransfer
                    ? (widget.isEditing
                        ? 'Editar transferencia'
                        : 'Nueva transferencia')
                    : (widget.isEditing ? 'Editar movimiento' : 'Nuevo movimiento'),
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              SegmentedButton<TransactionType>(
                showSelectedIcon: false, // gana ancho para 3 segmentos en pantallas angostas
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
                  ButtonSegment(
                    value: TransactionType.transfer,
                    label: Text('Transfer.'),
                    icon: Icon(Icons.swap_horiz),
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
              else if (isTransfer) ...[
                // Toggle de pago-a-tercero (S4): mover plata a otra persona NO es
                // una transferencia entre cuentas propias, es un GASTO con
                // categoría (si se registra como transferencia queda invisible en
                // reportes). Al apagarlo, cambiamos a "Gasto" y ahí se captura el
                // destinatario.
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('El destino es una cuenta mía'),
                  subtitle: const Text(
                      'Si le pagas a otra persona, es un gasto, no una transferencia.'),
                  value: true,
                  onChanged: (v) {
                    if (!v) setState(() => _type = TransactionType.expense);
                  },
                ),
                const SizedBox(height: 4),
                // Origen y destino. Para evitar elegir la misma cuenta, el destino
                // excluye el origen; la ValueKey recrea el campo al cambiar el
                // origen para que su valor nunca quede fuera de los ítems (N2).
                DropdownButtonFormField<int>(
                  initialValue: selectedAccountId,
                  decoration: const InputDecoration(labelText: 'De (origen)'),
                  items: [
                    for (final a in accounts)
                      DropdownMenuItem(
                        value: a.id,
                        child:
                            Text(a.archived ? '${a.name} (archivada)' : a.name),
                      ),
                  ],
                  onChanged: (v) => setState(() => _accountId = v),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<int>(
                  key: ValueKey('to-$selectedAccountId'),
                  initialValue: selectedToAccountId,
                  decoration: const InputDecoration(labelText: 'Para (destino)'),
                  items: [
                    for (final a in accounts.where((a) => a.id != selectedAccountId))
                      DropdownMenuItem(
                        value: a.id,
                        child:
                            Text(a.archived ? '${a.name} (archivada)' : a.name),
                      ),
                  ],
                  onChanged: (v) => setState(() => _toAccountId = v),
                ),
                if (transferNeedsMore) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Necesitas al menos dos cuentas para transferir.',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.error),
                  ),
                ],
              ] else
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
              // Una transferencia no lleva categoría (no es gasto ni ingreso).
              if (!isTransfer) ...[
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
                // Pago a un tercero (S4): a quién se le pagó. Solo en gastos.
                if (_type == TransactionType.expense) ...[
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _recipientController,
                    decoration: const InputDecoration(
                      labelText: '¿A quién le pagaste? (opcional)',
                      hintText: 'Nombre de la persona o negocio',
                    ),
                    textCapitalization: TextCapitalization.words,
                  ),
                ],
              ],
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
                onPressed:
                    _saving || !canSave ? null : () => _save(accounts),
                child: Text(_saving
                    ? 'Guardando…'
                    : (isTransfer
                        ? 'Guardar transferencia'
                        : 'Guardar movimiento')),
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
