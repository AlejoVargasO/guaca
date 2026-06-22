import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';

/// Hoja para agregar un crédito formal: tarjeta de crédito o préstamo (francés).
class CreditFormSheet extends ConsumerStatefulWidget {
  const CreditFormSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const CreditFormSheet(),
    );
  }

  @override
  ConsumerState<CreditFormSheet> createState() => _CreditFormSheetState();
}

class _CreditFormSheetState extends ConsumerState<CreditFormSheet> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _amount = TextEditingController();
  final _rate = TextEditingController(); // % E.A.
  final _minValue = TextEditingController(); // % o pesos según tipo
  final _term = TextEditingController(); // meses (préstamo)
  CreditType _type = CreditType.creditCard;
  MinPaymentType _minType = MinPaymentType.percentOfBalance;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _rate.dispose();
    _minValue.dispose();
    _term.dispose();
    super.dispose();
  }

  int _digits(TextEditingController c) =>
      int.tryParse(c.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;

  double _rateFraction() {
    final raw = _rate.text.replaceAll(',', '.').replaceAll(RegExp(r'[^0-9.]'), '');
    return (double.tryParse(raw) ?? 0) / 100;
  }

  double _minFraction() {
    final raw =
        _minValue.text.replaceAll(',', '.').replaceAll(RegExp(r'[^0-9.]'), '');
    return (double.tryParse(raw) ?? 0) / 100;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final repo = ref.read(creditRepositoryProvider);
    if (_type == CreditType.creditCard) {
      await repo.createCard(
        name: _name.text.trim(),
        currentBalance: _digits(_amount),
        tasaEa: _rateFraction(),
        minPaymentType: _minType,
        minPaymentValue: _minType == MinPaymentType.fixedAmount
            ? _digits(_minValue).toDouble()
            : _minFraction(),
      );
    } else {
      await repo.createLoan(
        name: _name.text.trim(),
        principal: _digits(_amount),
        tasaEa: _rateFraction(),
        termMonths: _digits(_term),
      );
    }
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final isCard = _type == CreditType.creditCard;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Nuevo crédito', style: theme.textTheme.titleLarge),
              const SizedBox(height: 16),
              SegmentedButton<CreditType>(
                segments: const [
                  ButtonSegment(
                      value: CreditType.creditCard,
                      label: Text('Tarjeta'),
                      icon: Icon(Icons.credit_card)),
                  ButtonSegment(
                      value: CreditType.loan,
                      label: Text('Préstamo'),
                      icon: Icon(Icons.account_balance_outlined)),
                ],
                selected: {_type},
                onSelectionChanged: (s) => setState(() => _type = s.first),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(
                    labelText: 'Nombre (p. ej. Visa Bancolombia)'),
                textCapitalization: TextCapitalization.sentences,
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Ponle un nombre' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _amount,
                decoration: InputDecoration(
                  labelText: isCard ? 'Saldo actual' : 'Monto del préstamo',
                  prefixText: r'$ ',
                ),
                keyboardType: TextInputType.number,
                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                validator: (_) => _digits(_amount) <= 0 ? 'Escribe el monto' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _rate,
                decoration: const InputDecoration(
                    labelText: 'Tasa de interés', suffixText: '% E.A.'),
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                validator: (_) =>
                    _rateFraction() <= 0 ? 'Escribe la tasa anual' : null,
              ),
              const SizedBox(height: 12),
              if (isCard) ...[
                SegmentedButton<MinPaymentType>(
                  segments: const [
                    ButtonSegment(
                        value: MinPaymentType.percentOfBalance,
                        label: Text('Mínimo %')),
                    ButtonSegment(
                        value: MinPaymentType.fixedAmount,
                        label: Text('Mínimo fijo')),
                  ],
                  selected: {_minType},
                  onSelectionChanged: (s) => setState(() => _minType = s.first),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _minValue,
                  decoration: InputDecoration(
                    labelText: 'Pago mínimo',
                    prefixText:
                        _minType == MinPaymentType.fixedAmount ? r'$ ' : null,
                    suffixText: _minType == MinPaymentType.percentOfBalance
                        ? '% del saldo'
                        : null,
                  ),
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  validator: (_) {
                    final ok = _minType == MinPaymentType.fixedAmount
                        ? _digits(_minValue) > 0
                        : _minFraction() > 0;
                    return ok ? null : 'Escribe el pago mínimo';
                  },
                ),
              ] else ...[
                TextFormField(
                  controller: _term,
                  decoration: const InputDecoration(
                      labelText: 'Plazo', suffixText: 'meses'),
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  validator: (_) =>
                      _digits(_term) <= 0 ? 'Escribe el plazo en meses' : null,
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving ? 'Guardando…' : 'Guardar crédito'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
