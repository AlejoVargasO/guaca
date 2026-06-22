import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/tables/informal_debts_table.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';

/// Hoja para registrar una deuda informal: gota a gota, fiado o préstamo
/// familiar. "Quién me debe / a quién le debo", con saldo corrido.
class InformalDebtFormSheet extends ConsumerStatefulWidget {
  const InformalDebtFormSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const InformalDebtFormSheet(),
    );
  }

  @override
  ConsumerState<InformalDebtFormSheet> createState() =>
      _InformalDebtFormSheetState();
}

class _InformalDebtFormSheetState
    extends ConsumerState<InformalDebtFormSheet> {
  final _formKey = GlobalKey<FormState>();
  final _person = TextEditingController();
  final _amount = TextEditingController();
  final _rate = TextEditingController();
  InformalDebtType _type = InformalDebtType.iOweThem;
  bool _hasInterest = false;
  InterestFrequency _frequency = InterestFrequency.monthly;
  bool _saving = false;

  @override
  void dispose() {
    _person.dispose();
    _amount.dispose();
    _rate.dispose();
    super.dispose();
  }

  int _amountValue() =>
      int.tryParse(_amount.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  double _rateFraction() {
    final raw = _rate.text.replaceAll(',', '.').replaceAll(RegExp(r'[^0-9.]'), '');
    return (double.tryParse(raw) ?? 0) / 100;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    await ref.read(informalDebtRepositoryProvider).createDebt(
          type: _type,
          personName: _person.text.trim(),
          initialAmount: _amountValue(),
          hasInterest: _hasInterest,
          interestRate: _hasInterest ? _rateFraction() : null,
          interestFrequency: _hasInterest ? _frequency : null,
        );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Deuda informal', style: theme.textTheme.titleLarge),
              const SizedBox(height: 16),
              SegmentedButton<InformalDebtType>(
                segments: const [
                  ButtonSegment(
                      value: InformalDebtType.iOweThem,
                      label: Text('Le debo'),
                      icon: Icon(Icons.call_made)),
                  ButtonSegment(
                      value: InformalDebtType.theyOweMe,
                      label: Text('Me deben'),
                      icon: Icon(Icons.call_received)),
                ],
                selected: {_type},
                onSelectionChanged: (s) => setState(() => _type = s.first),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _person,
                decoration:
                    const InputDecoration(labelText: '¿Quién? (nombre)'),
                textCapitalization: TextCapitalization.words,
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Escribe un nombre'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _amount,
                decoration: const InputDecoration(
                    labelText: 'Monto', prefixText: r'$ '),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                validator: (_) => _amountValue() <= 0 ? 'Escribe el monto' : null,
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Cobra interés (gota a gota)'),
                value: _hasInterest,
                onChanged: (v) => setState(() => _hasInterest = v),
              ),
              if (_hasInterest) ...[
                TextFormField(
                  controller: _rate,
                  decoration:
                      const InputDecoration(labelText: 'Tasa', suffixText: '%'),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  validator: (_) => _hasInterest && _rateFraction() <= 0
                      ? 'Escribe la tasa'
                      : null,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<InterestFrequency>(
                  initialValue: _frequency,
                  decoration: const InputDecoration(labelText: 'Cada'),
                  items: const [
                    DropdownMenuItem(
                        value: InterestFrequency.daily, child: Text('Día')),
                    DropdownMenuItem(
                        value: InterestFrequency.weekly, child: Text('Semana')),
                    DropdownMenuItem(
                        value: InterestFrequency.biweekly,
                        child: Text('Quincena')),
                    DropdownMenuItem(
                        value: InterestFrequency.monthly, child: Text('Mes')),
                  ],
                  onChanged: (v) => setState(
                      () => _frequency = v ?? InterestFrequency.monthly),
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving ? 'Guardando…' : 'Guardar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
