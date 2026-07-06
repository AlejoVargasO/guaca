import 'package:flutter/material.dart';
import 'package:guaca/core/widgets/sheet_insets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/informal_debts_table.dart';
import 'package:guaca/core/finance/rate_conversion.dart';
import 'package:guaca/core/money/money_input.dart';
import 'package:guaca/features/debts/presentation/debt_format.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';

/// Hoja para **registrar o editar** una deuda informal: gota a gota, fiado o
/// préstamo familiar. En modo edición ([debt] != null) cambia nombre, tipo,
/// descripción e interés sin tocar los movimientos (el monto inicial solo se
/// captura al crear; luego se ajusta con abono / aumentar).
class InformalDebtFormSheet extends ConsumerStatefulWidget {
  final InformalDebt? debt;

  const InformalDebtFormSheet({super.key, this.debt});

  bool get isEditing => debt != null;

  static Future<void> show(BuildContext context, {InformalDebt? debt}) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => InformalDebtFormSheet(debt: debt),
    );
  }

  @override
  ConsumerState<InformalDebtFormSheet> createState() =>
      _InformalDebtFormSheetState();
}

class _InformalDebtFormSheetState extends ConsumerState<InformalDebtFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _person;
  late final TextEditingController _amount;
  late final TextEditingController _rate;
  late final TextEditingController _description;
  late InformalDebtType _type;
  late bool _hasInterest;
  late InterestFrequency _frequency;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final d = widget.debt;
    _type = d?.type ?? InformalDebtType.iOweThem;
    _hasInterest = d?.hasInterest ?? false;
    _frequency = d?.interestFrequency ?? InterestFrequency.monthly;
    _person = TextEditingController(text: d?.personName ?? '');
    _amount = TextEditingController();
    _rate = TextEditingController(
      text: d?.interestRate != null ? _pct(d!.interestRate!) : '',
    );
    _description = TextEditingController(text: d?.description ?? '');
  }

  // Conserva hasta 4 decimales (y recorta ceros) para que abrir y guardar sin
  // tocar la tasa no la altere por redondeo (N26).
  String _pct(double fraction) {
    var s = (fraction * 100).toStringAsFixed(4);
    if (s.contains('.')) {
      s = s.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
    }
    return s.replaceAll('.', ',');
  }

  @override
  void dispose() {
    _person.dispose();
    _amount.dispose();
    _rate.dispose();
    _description.dispose();
    super.dispose();
  }

  double _rateFraction() {
    final raw = _rate.text
        .replaceAll(',', '.')
        .replaceAll(RegExp(r'[^0-9.]'), '');
    return (double.tryParse(raw) ?? 0) / 100;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final repo = ref.read(informalDebtRepositoryProvider);
    final description = _description.text.trim().isEmpty
        ? null
        : _description.text.trim();

    try {
      if (widget.isEditing) {
        await repo.updateDebt(
          id: widget.debt!.id,
          type: _type,
          personName: _person.text.trim(),
          description: description,
          hasInterest: _hasInterest,
          interestRate: _hasInterest ? _rateFraction() : null,
          interestFrequency: _hasInterest ? _frequency : null,
        );
      } else {
        await repo.createDebt(
          type: _type,
          personName: _person.text.trim(),
          description: description,
          initialAmount: moneyOrZero(_amount.text),
          hasInterest: _hasInterest,
          interestRate: _hasInterest ? _rateFraction() : null,
          interestFrequency: _hasInterest ? _frequency : null,
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo guardar la deuda. Inténtalo de nuevo.'),
        ),
      );
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = sheetBottomInset(context);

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
                widget.isEditing ? 'Editar deuda' : 'Deuda informal',
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              SegmentedButton<InformalDebtType>(
                segments: const [
                  ButtonSegment(
                    value: InformalDebtType.iOweThem,
                    label: Text('Le debo'),
                    icon: Icon(Icons.call_made),
                  ),
                  ButtonSegment(
                    value: InformalDebtType.theyOweMe,
                    label: Text('Me deben'),
                    icon: Icon(Icons.call_received),
                  ),
                ],
                selected: {_type},
                onSelectionChanged: (s) => setState(() => _type = s.first),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _person,
                decoration: const InputDecoration(
                  labelText: '¿Quién? (nombre)',
                ),
                textCapitalization: TextCapitalization.words,
                // La columna personName admite máx. 60 (N7).
                inputFormatters: [LengthLimitingTextInputFormatter(60)],
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Escribe un nombre'
                    : null,
              ),
              const SizedBox(height: 12),
              // El monto inicial solo se pide al crear; al editar se ajusta con
              // abono/aumentar (no se reescriben los movimientos).
              if (!widget.isEditing) ...[
                TextFormField(
                  controller: _amount,
                  decoration: const InputDecoration(
                    labelText: 'Monto',
                    prefixText: r'$ ',
                  ),
                  keyboardType: TextInputType.number,
                  inputFormatters: [ThousandsSeparatorInputFormatter()],
                  validator: (v) =>
                      validateMoney(v, emptyMessage: 'Escribe el monto'),
                ),
                const SizedBox(height: 12),
              ],
              TextFormField(
                controller: _description,
                decoration: const InputDecoration(
                  labelText: 'Motivo (opcional)',
                  hintText: 'mercado fiado, préstamo para la moto…',
                ),
                textCapitalization: TextCapitalization.sentences,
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
                  decoration: const InputDecoration(
                    labelText: 'Tasa',
                    suffixText: '%',
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  validator: (_) {
                    if (!_hasInterest) return null;
                    if (_rateFraction() <= 0) return 'Escribe la tasa';
                    // Tope de tasa: una diaria desorbitada llevaba la E.A. a
                    // Infinity y rompía DTI/Plan/Dashboard/Reportes (N5/N6).
                    final ea = periodicToEa(
                      _rateFraction(),
                      rateFrequencyOf(_frequency),
                    );
                    if (ea >= maxAnnualEffectiveRate) {
                      return 'La tasa es demasiado alta';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<InterestFrequency>(
                  initialValue: _frequency,
                  decoration: const InputDecoration(labelText: 'Cada'),
                  items: const [
                    DropdownMenuItem(
                      value: InterestFrequency.daily,
                      child: Text('Día'),
                    ),
                    DropdownMenuItem(
                      value: InterestFrequency.weekly,
                      child: Text('Semana'),
                    ),
                    DropdownMenuItem(
                      value: InterestFrequency.biweekly,
                      child: Text('Quincena'),
                    ),
                    DropdownMenuItem(
                      value: InterestFrequency.monthly,
                      child: Text('Mes'),
                    ),
                  ],
                  onChanged: (v) => setState(
                    () => _frequency = v ?? InterestFrequency.monthly,
                  ),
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
