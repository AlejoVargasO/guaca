import 'package:flutter/material.dart';
import 'package:guaca/core/widgets/sheet_insets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/finance/amortization.dart';
import 'package:guaca/core/finance/rate_conversion.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/money/money_input.dart';
import 'package:guaca/features/categories/presentation/category_icons.dart';
import 'package:guaca/features/categories/presentation/category_providers.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';

/// Hoja para registrar una **compra a cuotas** (MSI o diferida con interés) sobre
/// una tarjeta (N36/N37 Etapa 3). Crea un *plan* aparte: resta del cupo y de "Tu
/// dinero" por el total, sin tocar el saldo rotativo. Cada cuota se paga luego
/// desde la tarjeta ("Registrar cuota").
class InstallmentPurchaseFormSheet extends ConsumerStatefulWidget {
  final int creditId;
  final String cardName;

  const InstallmentPurchaseFormSheet({
    super.key,
    required this.creditId,
    required this.cardName,
  });

  static Future<void> show(
    BuildContext context, {
    required int creditId,
    required String cardName,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) =>
          InstallmentPurchaseFormSheet(creditId: creditId, cardName: cardName),
    );
  }

  @override
  ConsumerState<InstallmentPurchaseFormSheet> createState() =>
      _InstallmentPurchaseFormSheetState();
}

class _InstallmentPurchaseFormSheetState
    extends ConsumerState<InstallmentPurchaseFormSheet> {
  final _formKey = GlobalKey<FormState>();
  bool _saving = false;
  late final TextEditingController _descController;
  late final TextEditingController _amountController;
  late final TextEditingController _rateController;
  int _installments = 12;
  bool _withInterest = false; // false = MSI (0%)
  int? _categoryId;
  late DateTime _date;

  static const _installmentOptions = [3, 6, 12, 18, 24, 36, 48];

  @override
  void initState() {
    super.initState();
    _descController = TextEditingController();
    _amountController = TextEditingController();
    _rateController = TextEditingController();
    _date = DateTime.now();
  }

  @override
  void dispose() {
    _descController.dispose();
    _amountController.dispose();
    _rateController.dispose();
    super.dispose();
  }

  int _principal() => Money.tryParse(_amountController.text)?.pesos ?? 0;

  /// Tasa E.A. como fracción (0.24) a partir del campo en % ("24"). 0 si MSI o
  /// vacío.
  double _tasaEa() {
    if (!_withInterest) return 0;
    final raw = _rateController.text.trim().replaceAll(',', '.');
    final pct = double.tryParse(raw) ?? 0;
    return pct / 100;
  }

  /// La cuota mensual estimada con los datos actuales (para la vista previa).
  Money? _previewCuota() {
    final p = _principal();
    if (p <= 0 || _installments <= 0) return null;
    return frenchInstallment(
      principal: Money(p),
      monthlyRate: eaToMonthly(_tasaEa()),
      installments: _installments,
    );
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date.isAfter(now) ? now : _date,
      firstDate: DateTime(2015),
      lastDate: now,
    );
    if (picked != null) setState(() => _date = picked);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    // Guard de doble-tap (patrón _saving de todos los form sheets): sin él,
    // dos taps creaban dos planes idénticos que restaban doble de "Tu dinero"
    // y del cupo (auditoría final M12).
    setState(() => _saving = true);
    try {
      await ref
          .read(installmentRepositoryProvider)
          .createPlan(
            creditId: widget.creditId,
            description: _descController.text.trim(),
            categoryId: _categoryId,
            principal: _principal(),
            installments: _installments,
            tasaEa: _tasaEa(),
            purchaseDate: _date,
          );
    } catch (_) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo registrar la compra. Inténtalo de nuevo.'),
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
    final categories =
        ref.watch(expenseCategoriesProvider).value ?? const <Category>[];
    final cuota = _previewCuota();

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
      child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Comprar a cuotas', style: theme.textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(
                'Con ${widget.cardName}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _descController,
                decoration: const InputDecoration(
                  labelText: '¿Qué compraste?',
                  hintText: 'Nevera, computador…',
                ),
                textCapitalization: TextCapitalization.sentences,
                // La columna `description` admite máx. 60: capar al teclear evita
                // que createPlan falle con un error genérico (igual que las demás
                // hojas con columnas withLength).
                inputFormatters: [LengthLimitingTextInputFormatter(60)],
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? 'Escribe qué compraste'
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _amountController,
                decoration: const InputDecoration(
                  labelText: 'Monto total',
                  prefixText: r'$ ',
                ),
                keyboardType: TextInputType.number,
                inputFormatters: [ThousandsSeparatorInputFormatter()],
                onChanged: (_) => setState(() {}),
                validator: (v) => validateMoney(v),
              ),
              const SizedBox(height: 16),
              Text('Número de cuotas', style: theme.textTheme.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  for (final n in _installmentOptions)
                    ChoiceChip(
                      label: Text('$n'),
                      selected: _installments == n,
                      onSelected: (_) => setState(() => _installments = n),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('¿Cobra intereses?'),
                subtitle: Text(
                  _withInterest
                      ? 'Compra diferida con interés.'
                      : 'Meses sin intereses (MSI): 0%.',
                ),
                value: _withInterest,
                onChanged: (v) => setState(() => _withInterest = v),
              ),
              if (_withInterest) ...[
                const SizedBox(height: 4),
                TextFormField(
                  controller: _rateController,
                  decoration: const InputDecoration(
                    labelText: 'Tasa E.A. (%)',
                    hintText: 'Ej: 28,8',
                    suffixText: '% E.A.',
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  onChanged: (_) => setState(() {}),
                  validator: (v) {
                    if (!_withInterest) return null;
                    final raw = (v ?? '').trim().replaceAll(',', '.');
                    final pct = double.tryParse(raw);
                    if (pct == null || pct <= 0) return 'Escribe la tasa anual';
                    // Tope para no guardar una tasa absurda (la app la considera
                    // inválida en otros lados), como en la hoja de crédito.
                    if (pct / 100 >= maxAnnualEffectiveRate) {
                      return 'La tasa es demasiado alta';
                    }
                    return null;
                  },
                ),
              ],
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
              if (cuota != null) ...[
                const SizedBox(height: 16),
                Card(
                  color: theme.colorScheme.secondaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Icon(
                          Icons.event_repeat,
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Cuota: ${cuota.format()} × $_installments'
                            '${_withInterest ? '' : ' (sin interés)'}',
                            style: theme.textTheme.titleMedium?.copyWith(
                              color: theme.colorScheme.onSecondaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving ? 'Guardando…' : 'Registrar compra'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
