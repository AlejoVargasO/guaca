import 'package:flutter/material.dart';
import 'package:guaca/core/widgets/sheet_insets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/money/money_input.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';
import 'package:guaca/features/goals/presentation/goal_providers.dart';

/// Hoja para **crear o editar** una meta de ahorro: nombre, monto objetivo, fecha
/// límite opcional y la cuenta de ahorro de la que se lee el avance.
class GoalFormSheet extends ConsumerStatefulWidget {
  final Goal? goal;

  const GoalFormSheet({super.key, this.goal});

  bool get isEditing => goal != null;

  static Future<void> show(BuildContext context, {Goal? goal}) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => GoalFormSheet(goal: goal),
    );
  }

  @override
  ConsumerState<GoalFormSheet> createState() => _GoalFormSheetState();
}

class _GoalFormSheetState extends ConsumerState<GoalFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _target;
  DateTime? _deadline;
  int? _accountId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final g = widget.goal;
    _name = TextEditingController(text: g?.name ?? '');
    _target = TextEditingController(
        text: g != null ? groupThousands(g.targetAmount) : '');
    _deadline = g?.deadline;
    _accountId = g?.accountId;
  }

  @override
  void dispose() {
    _name.dispose();
    _target.dispose();
    super.dispose();
  }

  Future<void> _pickDeadline() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _deadline ?? DateTime(now.year, now.month + 1, now.day),
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 10, 12, 31),
    );
    if (picked != null) setState(() => _deadline = picked);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final repo = ref.read(goalRepositoryProvider);
    try {
      final target = moneyOrZero(_target.text);
      // Solo persiste el vínculo si la cuenta ligada sigue siendo de ahorro
      // activa (lo que muestra el dropdown). Si fue archivada o le cambiaron el
      // tipo, guarda "Sin cuenta": lo que se ve es lo que se guarda.
      final accounts = ref.read(accountsProvider).value ?? const <Account>[];
      final accountId = accounts
              .any((a) => a.id == _accountId && a.type == AccountType.ahorro)
          ? _accountId
          : null;
      if (widget.isEditing) {
        await repo.updateGoal(
          id: widget.goal!.id,
          name: _name.text.trim(),
          targetAmount: target,
          deadline: _deadline,
          accountId: accountId,
        );
      } else {
        await repo.createGoal(
          name: _name.text.trim(),
          targetAmount: target,
          deadline: _deadline,
          accountId: accountId,
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('No se pudo guardar la meta. Inténtalo de nuevo.')),
      );
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Borrar esta meta?'),
        content: const Text('Se quita de tu lista. Tu cuenta de ahorro no se toca.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar')),
          FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Borrar')),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(goalRepositoryProvider).deleteGoal(widget.goal!.id);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = sheetBottomInset(context);
    final accounts = ref.watch(accountsProvider).value ?? const <Account>[];
    final savings =
        accounts.where((a) => a.type == AccountType.ahorro).toList();
    final selectedAccount =
        savings.any((a) => a.id == _accountId) ? _accountId : null;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(widget.isEditing ? 'Editar meta' : 'Nueva meta',
                  style: theme.textTheme.titleLarge),
              const SizedBox(height: 16),
              TextFormField(
                controller: _name,
                decoration:
                    const InputDecoration(labelText: 'Nombre (p. ej. Viaje)'),
                textCapitalization: TextCapitalization.sentences,
                inputFormatters: [LengthLimitingTextInputFormatter(60)],
                validator: (v) =>
                    (v ?? '').trim().isEmpty ? 'Ponle un nombre' : null,
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _target,
                decoration: const InputDecoration(
                    labelText: 'Meta', prefixText: r'$ '),
                keyboardType: TextInputType.number,
                inputFormatters: [ThousandsSeparatorInputFormatter()],
                validator: (v) => validateMoney(v),
              ),
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event_outlined),
                title: const Text('Fecha límite (opcional)'),
                subtitle: Text(
                  _deadline == null
                      ? 'Sin fecha — sugerimos el aporte a 12 meses'
                      : MaterialLocalizations.of(context)
                          .formatMediumDate(_deadline!),
                ),
                trailing: _deadline == null
                    ? const Icon(Icons.calendar_today_outlined)
                    : IconButton(
                        tooltip: 'Quitar fecha',
                        icon: const Icon(Icons.clear),
                        onPressed: () => setState(() => _deadline = null),
                      ),
                onTap: _pickDeadline,
              ),
              const SizedBox(height: 8),
              if (savings.isEmpty)
                Text(
                  'Crea una cuenta de tipo "Ahorro" para medir tu avance hacia esta meta.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                )
              else
                DropdownButtonFormField<int?>(
                  initialValue: selectedAccount,
                  decoration: const InputDecoration(
                      labelText: 'Cuenta de ahorro (avance)'),
                  items: [
                    const DropdownMenuItem<int?>(
                      value: null,
                      child: Text('Sin cuenta'),
                    ),
                    for (final a in savings)
                      DropdownMenuItem<int?>(
                        value: a.id,
                        child: Text(a.name,
                            maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) => setState(() => _accountId = v),
                ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving ? 'Guardando…' : 'Guardar meta'),
              ),
              if (widget.isEditing) ...[
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: _saving ? null : _delete,
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Borrar meta'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
