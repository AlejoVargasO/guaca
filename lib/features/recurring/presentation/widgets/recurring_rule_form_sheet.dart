import 'package:flutter/material.dart';
import 'package:guaca/core/widgets/sheet_insets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/recurring_rules_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/money/money_input.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';
import 'package:guaca/features/categories/presentation/category_icons.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:guaca/features/categories/presentation/category_providers.dart';
import 'package:guaca/features/recurring/domain/recurrence_schedule.dart';
import 'package:guaca/features/recurring/presentation/recurring_providers.dart';

/// Etiqueta legible de cada frecuencia para el desplegable.
String frequencyLabel(RecurringFrequency f) => switch (f) {
  RecurringFrequency.semanal => 'Cada semana',
  RecurringFrequency.quincenal => 'Cada quincena (14 días)',
  RecurringFrequency.mensual => 'Cada mes',
  RecurringFrequency.anual => 'Cada año',
};

/// Hoja inferior para **crear o editar** un pago/ingreso recurrente.
class RecurringRuleFormSheet extends ConsumerStatefulWidget {
  final RecurringRule? rule;

  const RecurringRuleFormSheet({super.key, this.rule});

  bool get isEditing => rule != null;

  static Future<void> show(BuildContext context, {RecurringRule? rule}) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => RecurringRuleFormSheet(rule: rule),
    );
  }

  @override
  ConsumerState<RecurringRuleFormSheet> createState() =>
      _RecurringRuleFormSheetState();
}

class _RecurringRuleFormSheetState
    extends ConsumerState<RecurringRuleFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _amountController;
  late final TextEditingController _dayController;
  late TransactionType _type;
  int? _accountId;

  /// Tarjeta de crédito como fuente del GASTO (v18): servicios/suscripciones
  /// con cargo automático a la tarjeta. Excluyente con [_accountId].
  int? _creditId;
  int? _categoryId;
  late RecurringFrequency _frequency;
  late DateTime _startDate;
  DateTime? _endDate;
  late bool _autoRegister;
  late bool _isActive;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final r = widget.rule;
    _nameController = TextEditingController(text: r?.name ?? '');
    _amountController = TextEditingController(
      text: r != null ? groupThousands(r.amount) : '',
    );
    _dayController = TextEditingController(
      text: r?.dayOfMonth?.toString() ?? '',
    );
    // Las recurrencias solo son gasto o ingreso (no transferencia).
    _type = (r?.type == TransactionType.income)
        ? TransactionType.income
        : TransactionType.expense;
    _accountId = r?.accountId;
    _creditId = r?.creditId;
    _categoryId = r?.categoryId;
    _frequency = r?.frequency ?? RecurringFrequency.mensual;
    _startDate = r?.startDate ?? DateTime.now();
    _endDate = r?.endDate;
    _autoRegister = r?.autoRegister ?? false;
    _isActive = r?.isActive ?? true;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _amountController.dispose();
    _dayController.dispose();
    super.dispose();
  }

  static bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  /// Cuenta saneada: la elegida si sigue en la lista; si no, la primera (o null).
  int? _resolveAccountId(List<Account> accounts) =>
      accounts.any((a) => a.id == _accountId)
      ? _accountId
      : (accounts.isNotEmpty ? accounts.first.id : null);

  Future<void> _pickDate({required bool isStart}) async {
    final now = DateTime.now();
    final base = isStart ? _startDate : (_endDate ?? _startDate);
    // La fecha de fin no puede ser anterior al inicio (una regla con fin <
    // inicio queda zombi: muestra vencimiento pero jamás registra nada).
    final firstDate = isStart ? DateTime(2015) : _startDate;
    final picked = await showDatePicker(
      context: context,
      initialDate: base.isBefore(firstDate) ? firstDate : base,
      firstDate: firstDate,
      lastDate: DateTime(now.year + 6),
    );
    if (picked != null) {
      setState(() {
        if (isStart) {
          _startDate = picked;
          if (_endDate != null && _endDate!.isBefore(picked)) _endDate = null;
        } else {
          _endDate = picked;
        }
      });
    }
  }

  Future<void> _save(List<Account> accounts, List<Credit> cards) async {
    if (!_formKey.currentState!.validate()) return;
    // Fuente: tarjeta elegida (solo gastos) o cuenta saneada; exactamente una.
    int? accountId;
    int? creditId;
    if (_type == TransactionType.expense &&
        _creditId != null &&
        cards.any((c) => c.id == _creditId)) {
      creditId = _creditId;
    } else {
      accountId = _resolveAccountId(accounts);
      if (accountId == null &&
          _type == TransactionType.expense &&
          cards.isNotEmpty) {
        creditId = cards.first.id; // sin cuentas pero con tarjeta: usable
      }
    }
    if (accountId == null && creditId == null) return;

    setState(() => _saving = true);
    final repo = ref.read(recurringRuleRepositoryProvider);
    final amount = Money.tryParse(_amountController.text)?.pesos ?? 0;
    final name = _nameController.text.trim();
    final dayOfMonth = _frequency == RecurringFrequency.mensual
        ? int.tryParse(_dayController.text.trim())
        : null;
    final categoryId = _type == TransactionType.expense ? _categoryId : null;

    try {
      if (widget.isEditing) {
        final r = widget.rule!;
        // Si el usuario NO tocó el calendario (el caso común: corregir el
        // monto porque Netflix subió de precio), se preserva el `nextDueDate`
        // vivo: recalcularlo desde `startDate` lo mandaba meses al pasado y el
        // motor re-materializaba TODAS las ocurrencias ya registradas (dinero
        // duplicado — auditoría final H4). Si el calendario SÍ cambió, el
        // próximo vencimiento es la primera ocurrencia >= hoy (nunca en el
        // pasado).
        final calendarUnchanged =
            _sameDay(_startDate, r.startDate) &&
            _frequency == r.frequency &&
            dayOfMonth == r.dayOfMonth;
        final DateTime nextDueDate;
        if (calendarUnchanged) {
          nextDueDate = r.nextDueDate;
        } else {
          final now = DateTime.now();
          final todayMidnight = DateTime(now.year, now.month, now.day);
          final start = DateTime(
            _startDate.year,
            _startDate.month,
            _startDate.day,
          );
          nextDueDate = start.isBefore(todayMidnight)
              ? advancePastDate(
                  frequency: _frequency,
                  dayOfMonth: dayOfMonth,
                  from: start,
                  after: todayMidnight.subtract(const Duration(days: 1)),
                )
              : start;
        }
        await repo.updateRule(
          id: r.id,
          name: name,
          type: _type,
          amount: amount,
          categoryId: categoryId,
          accountId: accountId,
          creditId: creditId,
          frequency: _frequency,
          dayOfMonth: dayOfMonth,
          startDate: _startDate,
          endDate: _endDate,
          isActive: _isActive,
          autoRegister: _autoRegister,
          nextDueDate: nextDueDate,
        );
      } else {
        await repo.createRule(
          name: name,
          type: _type,
          amount: amount,
          categoryId: categoryId,
          accountId: accountId,
          creditId: creditId,
          frequency: _frequency,
          dayOfMonth: dayOfMonth,
          startDate: _startDate,
          endDate: _endDate,
          autoRegister: _autoRegister,
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo guardar la regla. Inténtalo de nuevo.'),
        ),
      );
      return;
    }

    // Reagenda los recordatorios para reflejar el cambio. Accesorio: un fallo
    // del plugin no debe tumbar el guardado ya hecho.
    await _refreshReminders();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    await ref.read(recurringRuleRepositoryProvider).deleteRule(widget.rule!.id);
    await _refreshReminders();
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _refreshReminders() async {
    try {
      await ref
          .read(paymentReminderServiceProvider)
          .refreshSchedule(now: DateTime.now());
    } catch (_) {
      // La regla ya quedó guardada; el recordatorio es secundario.
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = sheetBottomInset(context);

    final active = ref.watch(accountsProvider).value ?? const <Account>[];
    final all = ref.watch(allAccountsProvider).value ?? const <Account>[];
    // En edición, si la cuenta de la regla fue archivada, la añadimos para que el
    // desplegable no quede en blanco (mismo patrón que el entry sheet, N2/H4).
    final Account? ruleAccount = () {
      final r = widget.rule;
      if (r == null) return null;
      final matches = all.where((a) => a.id == r.accountId);
      return matches.isEmpty ? null : matches.first;
    }();
    final accounts = <Account>[
      ...active,
      if (ruleAccount != null && !active.any((a) => a.id == ruleAccount.id))
        ruleAccount,
    ];

    // Tarjetas como fuente (solo gastos, v18). En edición, si la tarjeta de la
    // regla quedó saldada (fuera de las activas), se añade para que el
    // desplegable no quede en blanco — mismo patrón que la cuenta archivada.
    final activeCards = ref.watch(activeCreditCardsProvider);
    final allCredits = ref.watch(allCreditsProvider).value ?? const <Credit>[];
    final Credit? ruleCard = () {
      final id = widget.rule?.creditId;
      if (id == null) return null;
      final matches = allCredits.where((c) => c.id == id);
      return matches.isEmpty ? null : matches.first;
    }();
    final cards = <Credit>[
      ...activeCards,
      if (ruleCard != null && !activeCards.any((c) => c.id == ruleCard.id))
        ruleCard,
    ];

    final isExpense = _type == TransactionType.expense;
    // Clave del desplegable combinado: 'a:<id>' cuenta, 'c:<id>' tarjeta.
    final String? selectedSource = () {
      if (isExpense &&
          _creditId != null &&
          cards.any((c) => c.id == _creditId)) {
        return 'c:$_creditId';
      }
      final accId = _resolveAccountId(accounts);
      if (accId != null) return 'a:$accId';
      if (isExpense && cards.isNotEmpty) return 'c:${cards.first.id}';
      return null;
    }();
    final noSource = accounts.isEmpty && (!isExpense || cards.isEmpty);

    final categories =
        (_type == TransactionType.expense
                ? ref.watch(expenseCategoriesProvider)
                : ref.watch(incomeCategoriesProvider))
            .value ??
        const <Category>[];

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
                widget.isEditing ? 'Editar pago fijo' : 'Nuevo pago fijo',
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              SegmentedButton<TransactionType>(
                showSelectedIcon: false,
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
                  _categoryId = null;
                  // Un ingreso no puede ir a una tarjeta: al cambiar de tipo
                  // la fuente vuelve a cuenta.
                  if (_type == TransactionType.income) _creditId = null;
                }),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _nameController,
                decoration: const InputDecoration(
                  labelText: 'Nombre',
                  hintText: 'Arriendo, Netflix, Nómina…',
                ),
                textCapitalization: TextCapitalization.sentences,
                maxLength: 60,
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Ponle un nombre' : null,
              ),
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
              if (noSource)
                Card(
                  color: theme.colorScheme.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      isExpense
                          ? 'Primero crea una cuenta (pestaña Cuentas) o una '
                                'tarjeta (pestaña Deudas).'
                          : 'Primero crea una cuenta en la pestaña Cuentas.',
                      style: TextStyle(
                        color: theme.colorScheme.onErrorContainer,
                      ),
                    ),
                  ),
                )
              else
                // Fuente combinada: cuentas y — para gastos — tarjetas (los
                // servicios/suscripciones suelen cobrarse automático a la
                // tarjeta; hallazgo del 1er tester). El gasto con tarjeta sube
                // su deuda, como cualquier compra con tarjeta.
                DropdownButtonFormField<String>(
                  // La clave fuerza rebuild al cambiar tipo (los items cambian).
                  key: ValueKey('source-$_type'),
                  initialValue: selectedSource,
                  decoration: InputDecoration(
                    labelText: isExpense
                        ? 'Sale de (cuenta o tarjeta)'
                        : 'Cuenta',
                  ),
                  items: [
                    for (final a in accounts)
                      DropdownMenuItem(
                        value: 'a:${a.id}',
                        child: Text(
                          a.archived ? '${a.name} (archivada)' : a.name,
                        ),
                      ),
                    if (isExpense)
                      for (final c in cards)
                        DropdownMenuItem(
                          value: 'c:${c.id}',
                          child: Text('${c.name} · tarjeta'),
                        ),
                  ],
                  onChanged: (v) => setState(() {
                    if (v == null) return;
                    if (v.startsWith('c:')) {
                      _creditId = int.parse(v.substring(2));
                      _accountId = null;
                    } else {
                      _accountId = int.parse(v.substring(2));
                      _creditId = null;
                    }
                  }),
                ),
              if (_type == TransactionType.expense) ...[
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
              ],
              const SizedBox(height: 16),
              DropdownButtonFormField<RecurringFrequency>(
                initialValue: _frequency,
                decoration: const InputDecoration(labelText: 'Cada cuánto'),
                items: [
                  for (final f in RecurringFrequency.values)
                    DropdownMenuItem(value: f, child: Text(frequencyLabel(f))),
                ],
                onChanged: (v) => setState(() => _frequency = v ?? _frequency),
              ),
              if (_frequency == RecurringFrequency.mensual) ...[
                const SizedBox(height: 12),
                TextFormField(
                  controller: _dayController,
                  decoration: const InputDecoration(
                    labelText: 'Día del mes (opcional)',
                    hintText:
                        '1 a 31 — si lo dejas vacío, usa el día de inicio',
                  ),
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  validator: (v) {
                    final s = (v ?? '').trim();
                    if (s.isEmpty) return null;
                    final d = int.tryParse(s);
                    if (d == null || d < 1 || d > 31) return 'Día entre 1 y 31';
                    return null;
                  },
                ),
              ],
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () => _pickDate(isStart: true),
                icon: const Icon(Icons.event_outlined),
                label: Text(
                  'Inicio: ${MaterialLocalizations.of(context).formatMediumDate(_startDate)}',
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () => _pickDate(isStart: false),
                icon: const Icon(Icons.event_busy_outlined),
                label: Text(
                  _endDate == null
                      ? 'Sin fecha de fin'
                      : 'Hasta: ${MaterialLocalizations.of(context).formatMediumDate(_endDate!)}',
                ),
              ),
              if (_endDate != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() => _endDate = null),
                    child: const Text('Quitar fecha de fin'),
                  ),
                ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Registrar automáticamente'),
                subtitle: const Text(
                  'Si está activo, lo anotamos solo al vencer. Si no, te '
                  'recordamos para que lo confirmes.',
                ),
                value: _autoRegister,
                onChanged: (v) => setState(() => _autoRegister = v),
              ),
              if (widget.isEditing)
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Activa'),
                  subtitle: const Text(
                    'Desactívala para pausarla sin borrarla.',
                  ),
                  value: _isActive,
                  onChanged: (v) => setState(() => _isActive = v),
                ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving || noSource
                    ? null
                    : () => _save(accounts, cards),
                child: Text(_saving ? 'Guardando…' : 'Guardar pago fijo'),
              ),
              if (widget.isEditing) ...[
                const SizedBox(height: 4),
                TextButton.icon(
                  onPressed: _saving ? null : _delete,
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Eliminar pago fijo'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
