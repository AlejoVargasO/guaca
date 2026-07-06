import 'package:flutter/material.dart';
import 'package:guaca/core/widgets/sheet_insets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/core/finance/rate_conversion.dart';
import 'package:guaca/core/money/money_input.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';

/// Hoja para **crear o editar** un crédito formal: tarjeta de crédito o préstamo
/// (sistema francés). Si recibe un [credit], entra en modo edición (H10).
class CreditFormSheet extends ConsumerStatefulWidget {
  final Credit? credit;

  const CreditFormSheet({super.key, this.credit});

  bool get isEditing => credit != null;

  static Future<void> show(BuildContext context, {Credit? credit}) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => CreditFormSheet(credit: credit),
    );
  }

  @override
  ConsumerState<CreditFormSheet> createState() => _CreditFormSheetState();
}

class _CreditFormSheetState extends ConsumerState<CreditFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _amount;
  late final TextEditingController
  _principal; // solo préstamo, modo edición (N12)
  late final TextEditingController _rate;
  late final TextEditingController _minValue;
  late final TextEditingController _minFloor;
  late final TextEditingController _term;
  late final TextEditingController _limit;
  late final TextEditingController _cutDay;
  late final TextEditingController _dueDay;
  late final TextEditingController _cuotaManejo;
  late CreditType _type;
  late MinPaymentType _minType;
  late CreditModality _modality;
  bool _saving = false;

  /// Saldo con el que se precargó el campo: si el usuario NO lo toca, el
  /// guardado no lo reescribe. Sin esto, un cobro de cuota de manejo que
  /// aterrizara con la hoja abierta (onResume) se borraba de la deuda al
  /// guardar, dejando su gasto huérfano en los reportes (auditoría final L18).
  int? _initialBalance;

  @override
  void initState() {
    super.initState();
    final c = widget.credit;
    _initialBalance = c?.currentBalance;
    _type = c?.type ?? CreditType.creditCard;
    _minType = c?.minPaymentType ?? MinPaymentType.percentOfBalance;
    _modality = c?.modality ?? CreditModality.consumo;
    _name = TextEditingController(text: c?.name ?? '');
    _amount = TextEditingController(
      text: c != null ? groupThousands(c.currentBalance) : '',
    );
    _principal = TextEditingController(
      text: c?.principalOriginal != null
          ? groupThousands(c!.principalOriginal!)
          : '',
    );
    _rate = TextEditingController(text: c != null ? _pct(c.tasaEa) : '');
    _minValue = TextEditingController(
      text: c == null
          ? ''
          : (c.minPaymentType == MinPaymentType.fixedAmount
                ? groupThousands((c.minPaymentValue ?? 0).round())
                : _pct(c.minPaymentValue ?? 0)),
    );
    _minFloor = TextEditingController(
      text: c?.minPaymentFloor != null
          ? groupThousands(c!.minPaymentFloor!)
          : '',
    );
    _term = TextEditingController(text: c?.termMonths?.toString() ?? '');
    _limit = TextEditingController(
      text: c?.creditLimit != null ? groupThousands(c!.creditLimit!) : '',
    );
    _cutDay = TextEditingController(text: c?.cutDay?.toString() ?? '');
    _dueDay = TextEditingController(text: c?.paymentDueDay?.toString() ?? '');
    _cuotaManejo = TextEditingController(
      text: c?.cuotaManejo != null ? groupThousands(c!.cuotaManejo!) : '',
    );
  }

  /// Formatea una fracción E.A. (0.2879) como porcentaje legible ("28,79").
  /// Conserva hasta 4 decimales (y recorta ceros), para que abrir y guardar el
  /// form sin tocar la tasa no la altere por redondeo a 2 decimales (N26).
  String _pct(double fraction) {
    var s = (fraction * 100).toStringAsFixed(4);
    if (s.contains('.')) {
      s = s.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
    }
    return s.replaceAll('.', ',');
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _principal.dispose();
    _rate.dispose();
    _minValue.dispose();
    _minFloor.dispose();
    _term.dispose();
    _limit.dispose();
    _cutDay.dispose();
    _dueDay.dispose();
    _cuotaManejo.dispose();
    super.dispose();
  }

  int _money(TextEditingController c) => moneyOrZero(c.text);

  double _rateFraction() {
    final raw = _rate.text
        .replaceAll(',', '.')
        .replaceAll(RegExp(r'[^0-9.]'), '');
    return (double.tryParse(raw) ?? 0) / 100;
  }

  double _minFraction() {
    final raw = _minValue.text
        .replaceAll(',', '.')
        .replaceAll(RegExp(r'[^0-9.]'), '');
    return (double.tryParse(raw) ?? 0) / 100;
  }

  int? _day(TextEditingController c) {
    final v = int.tryParse(c.text.trim());
    if (v == null || v < 1 || v > 31) return null;
    return v;
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final repo = ref.read(creditRepositoryProvider);
    final isCard = _type == CreditType.creditCard;

    try {
      if (isCard) {
        final minValue = _minType == MinPaymentType.fixedAmount
            ? _money(_minValue).toDouble()
            : _minFraction();
        final floor = _minType == MinPaymentType.percentOfBalance
            ? (_money(_minFloor) > 0 ? _money(_minFloor) : null)
            : null;
        if (widget.isEditing) {
          await repo.updateCard(
            id: widget.credit!.id,
            name: _name.text.trim(),
            // null = el usuario no tocó el saldo: no pisar el valor vivo (L18).
            currentBalance: _money(_amount) == _initialBalance
                ? null
                : _money(_amount),
            tasaEa: _rateFraction(),
            creditLimit: _money(_limit) > 0 ? _money(_limit) : null,
            cutDay: _day(_cutDay),
            paymentDueDay: _day(_dueDay),
            minPaymentType: _minType,
            minPaymentValue: minValue,
            minPaymentFloor: floor,
            modality: _modality,
            cuotaManejo: _money(_cuotaManejo) > 0 ? _money(_cuotaManejo) : null,
          );
        } else {
          await repo.createCard(
            name: _name.text.trim(),
            currentBalance: _money(_amount),
            tasaEa: _rateFraction(),
            creditLimit: _money(_limit) > 0 ? _money(_limit) : null,
            cutDay: _day(_cutDay),
            paymentDueDay: _day(_dueDay),
            minPaymentType: _minType,
            minPaymentValue: minValue,
            minPaymentFloor: floor,
            modality: _modality,
            cuotaManejo: _money(_cuotaManejo) > 0 ? _money(_cuotaManejo) : null,
          );
        }
      } else {
        if (widget.isEditing) {
          await repo.updateLoan(
            id: widget.credit!.id,
            name: _name.text.trim(),
            // null = el usuario no tocó el saldo: no pisar el valor vivo (L18).
            currentBalance: _money(_amount) == _initialBalance
                ? null
                : _money(_amount),
            // Monto original editable (N12): cae al saldo actual si quedó vacío.
            principal: _money(_principal) > 0
                ? _money(_principal)
                : _money(_amount),
            tasaEa: _rateFraction(),
            termMonths: _money(_term),
            paymentDueDay: _day(_dueDay),
          );
        } else {
          await repo.createLoan(
            name: _name.text.trim(),
            principal: _money(_amount),
            tasaEa: _rateFraction(),
            termMonths: _money(_term),
            paymentDueDay: _day(_dueDay),
          );
        }
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo guardar el crédito. Inténtalo de nuevo.'),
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
              Text(
                widget.isEditing ? 'Editar crédito' : 'Nuevo crédito',
                style: theme.textTheme.titleLarge,
              ),
              const SizedBox(height: 16),
              SegmentedButton<CreditType>(
                segments: const [
                  ButtonSegment(
                    value: CreditType.creditCard,
                    label: Text('Tarjeta'),
                    icon: Icon(Icons.credit_card),
                  ),
                  ButtonSegment(
                    value: CreditType.loan,
                    label: Text('Préstamo'),
                    icon: Icon(Icons.account_balance_outlined),
                  ),
                ],
                selected: {_type},
                // En edición no se cambia el tipo (campos distintos por tipo).
                onSelectionChanged: widget.isEditing
                    ? null
                    : (s) => setState(() => _type = s.first),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _name,
                decoration: const InputDecoration(
                  labelText: 'Nombre (p. ej. Visa Bancolombia)',
                ),
                textCapitalization: TextCapitalization.sentences,
                // La columna name de crédito admite máx. 60 (N7).
                inputFormatters: [LengthLimitingTextInputFormatter(60)],
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Ponle un nombre' : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _amount,
                decoration: InputDecoration(
                  // "Deuda", no "Saldo": el 1er tester real puso aquí su cupo
                  // DISPONIBLE (la cifra grande de la app del banco) y la
                  // utilización salió al revés. El helper trae la fórmula.
                  labelText: isCard ? 'Deuda actual' : 'Saldo actual',
                  prefixText: r'$ ',
                  // Una tarjeta nueva sin deuda es un caso NORMAL (debe existir
                  // como Credit para anotar compras con tarjeta).
                  helperText: isCard
                      ? 'Lo que DEBES hoy, no tu cupo disponible '
                            '(deuda = cupo total − disponible). Tarjeta nueva: 0.'
                      : null,
                  helperMaxLines: 3,
                ),
                keyboardType: TextInputType.number,
                inputFormatters: [ThousandsSeparatorInputFormatter()],
                // La tarjeta admite $0 (nueva sin deuda, o rotativo en 0 con
                // planes/cuota activos — estado que el propio modelo produce);
                // el préstamo exige >0 porque en creación este campo define la
                // cuota francesa (auditoría final M13).
                validator: (v) => validateMoney(
                  v,
                  requirePositive: _type != CreditType.creditCard,
                  emptyMessage: 'Escribe el monto',
                ),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _rate,
                decoration: const InputDecoration(
                  labelText: 'Tasa de interés',
                  suffixText: '% E.A.',
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                validator: (_) {
                  final ea = _rateFraction();
                  if (ea <= 0) return 'Escribe la tasa anual';
                  if (ea >= maxAnnualEffectiveRate) {
                    return 'La tasa es demasiado alta';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<CreditModality>(
                initialValue: _modality,
                decoration: const InputDecoration(labelText: 'Modalidad'),
                items: const [
                  DropdownMenuItem(
                    value: CreditModality.consumo,
                    child: Text('Consumo / ordinario'),
                  ),
                  DropdownMenuItem(
                    value: CreditModality.bajoMonto,
                    child: Text('Crédito de bajo monto'),
                  ),
                ],
                onChanged: (v) =>
                    setState(() => _modality = v ?? CreditModality.consumo),
              ),
              const SizedBox(height: 12),
              if (isCard) ...[
                SegmentedButton<MinPaymentType>(
                  segments: const [
                    ButtonSegment(
                      value: MinPaymentType.percentOfBalance,
                      label: Text('Mínimo %'),
                    ),
                    ButtonSegment(
                      value: MinPaymentType.fixedAmount,
                      label: Text('Mínimo fijo'),
                    ),
                  ],
                  selected: {_minType},
                  onSelectionChanged: (s) => setState(() => _minType = s.first),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _minValue,
                  decoration: InputDecoration(
                    // Estimación y OPCIONAL (hallazgo del 1er tester): en la
                    // vida real el banco recalcula el mínimo cada mes según el
                    // consumo — aquí no es una regla dura, es el insumo de las
                    // simulaciones. Vacío = no se muestra la trampa (los
                    // consumidores de cardMinRule ya manejan la ausencia).
                    labelText: 'Pago mínimo (estimado)',
                    prefixText: _minType == MinPaymentType.fixedAmount
                        ? r'$ '
                        : null,
                    suffixText: _minType == MinPaymentType.percentOfBalance
                        ? '% del saldo'
                        : null,
                    helperText:
                        'El banco lo recalcula cada mes según tu consumo: pon '
                        'el del último extracto o un estimado. Lo usamos para '
                        'simular la trampa del pago mínimo y tu plan de '
                        'salida. Puedes dejarlo vacío.',
                    helperMaxLines: 4,
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                ),
                if (_minType == MinPaymentType.percentOfBalance) ...[
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _minFloor,
                    decoration: const InputDecoration(
                      labelText: 'Piso del mínimo (opcional)',
                      prefixText: r'$ ',
                      helperText: 'El mínimo nunca baja de este valor',
                    ),
                    keyboardType: TextInputType.number,
                    inputFormatters: [ThousandsSeparatorInputFormatter()],
                  ),
                ],
                const SizedBox(height: 12),
                TextFormField(
                  controller: _limit,
                  decoration: const InputDecoration(
                    labelText: 'Cupo total (opcional)',
                    prefixText: r'$ ',
                  ),
                  keyboardType: TextInputType.number,
                  inputFormatters: [ThousandsSeparatorInputFormatter()],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _cutDay,
                        decoration: const InputDecoration(
                          labelText: 'Día de corte',
                          hintText: '1–31',
                        ),
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _dueDay,
                        decoration: const InputDecoration(
                          labelText: 'Día límite pago',
                          hintText: '1–31',
                        ),
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _cuotaManejo,
                  decoration: const InputDecoration(
                    labelText: 'Cuota de manejo (opcional)',
                    prefixText: r'$ ',
                    suffixText: '/ mes',
                    helperText:
                        'La cobramos sola cada mes como gasto en la tarjeta.',
                  ),
                  keyboardType: TextInputType.number,
                  inputFormatters: [ThousandsSeparatorInputFormatter()],
                ),
              ] else ...[
                // El monto original del préstamo define la cuota francesa. En
                // creación, el "Saldo actual" ES el original; al editar lo
                // exponemos para poder corregir un principal mal capturado, que
                // antes quedaba anclado para siempre (cuota/meses/DTI). N12.
                if (widget.isEditing) ...[
                  TextFormField(
                    controller: _principal,
                    decoration: const InputDecoration(
                      labelText: 'Monto original del préstamo',
                      prefixText: r'$ ',
                      helperText: 'Define tu cuota. El saldo actual va arriba.',
                    ),
                    keyboardType: TextInputType.number,
                    inputFormatters: [ThousandsSeparatorInputFormatter()],
                    validator: (v) => validateMoney(
                      v,
                      emptyMessage: 'Escribe el monto original',
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                TextFormField(
                  controller: _term,
                  decoration: const InputDecoration(
                    labelText: 'Plazo',
                    suffixText: 'meses',
                  ),
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  validator: (_) =>
                      _money(_term) <= 0 ? 'Escribe el plazo en meses' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _dueDay,
                  decoration: const InputDecoration(
                    labelText: 'Día de pago (opcional)',
                    hintText: '1–31',
                  ),
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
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
