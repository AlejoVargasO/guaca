import 'package:flutter/material.dart';
import 'package:guaca/core/widgets/sheet_insets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/money/money_input.dart';
import 'package:guaca/features/accounts/domain/institution.dart';
import 'package:guaca/features/accounts/presentation/account_format.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';

/// Hoja inferior para **crear o editar** una cuenta.
/// Si recibe un [account], entra en modo edición.
class AccountFormSheet extends ConsumerStatefulWidget {
  final Account? account;

  const AccountFormSheet({super.key, this.account});

  bool get isEditing => account != null;

  static Future<void> show(BuildContext context, {Account? account}) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => AccountFormSheet(account: account),
    );
  }

  @override
  ConsumerState<AccountFormSheet> createState() => _AccountFormSheetState();
}

class _AccountFormSheetState extends ConsumerState<AccountFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _balanceController;
  late final TextEditingController _rateController;
  late AccountType _type;
  String? _institutionCode;
  late bool _gmfExempt;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final a = widget.account;
    _nameController = TextEditingController(text: a?.name ?? '');
    _balanceController = TextEditingController(
      text: a != null ? groupThousands(a.balance) : '',
    );
    _rateController = TextEditingController(
      text: a?.interestRateEa != null ? _pctText(a!.interestRateEa!) : '',
    );
    _type = a?.type ?? AccountType.efectivo;
    _institutionCode = a?.institutionCode;
    _gmfExempt = a?.gmfExempt ?? false;
  }

  /// Estos tipos sí pertenecen a una institución; el efectivo y "otro", no.
  bool get _needsInstitution =>
      _type == AccountType.cuentaBancaria ||
      _type == AccountType.billetera ||
      _type == AccountType.ahorro ||
      _type == AccountType.cdt;

  /// Tipos que pueden rendir (Nu, bolsillos, CDTs); el efectivo no.
  bool get _canYield => _type != AccountType.efectivo;

  /// Formatea una fracción E.A. como texto editable ("13" o "12,5").
  static String _pctText(double fraction) {
    var s = (fraction * 100).toStringAsFixed(2);
    if (s.contains('.')) {
      s = s.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
    }
    return s.replaceAll('.', ',');
  }

  double? _rateFraction() {
    final raw = _rateController.text
        .replaceAll(',', '.')
        .replaceAll(RegExp(r'[^0-9.]'), '');
    if (raw.isEmpty) return null;
    final pct = double.tryParse(raw);
    if (pct == null || pct <= 0) return null;
    return pct / 100;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _balanceController.dispose();
    _rateController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    // Saldo vacío = 0; si hay texto, el validator ya garantizó que parsea.
    final balance = _balanceController.text.trim().isEmpty
        ? 0
        : (Money.tryParse(
                _balanceController.text,
                allowNegative: true,
              )?.pesos ??
              0);

    // Editar el saldo a mano no recalcula los movimientos: avisamos para que el
    // usuario sepa que va a desacoplar el saldo de su historial.
    if (widget.isEditing && balance != widget.account!.balance) {
      final ok = await _confirm(
        title: 'Cambiar el saldo a mano',
        message:
            'Vas a fijar el saldo en ${Money(balance).format()}. Esto no '
            'recalcula tus movimientos; el saldo quedará independiente de tu '
            'historial. ¿Continuar?',
        confirmLabel: 'Sí, cambiar',
      );
      if (ok != true) return;
    }

    setState(() => _saving = true);
    final institutionCode = _needsInstitution ? _institutionCode : null;
    final repo = ref.read(accountRepositoryProvider);

    try {
      final gmfExempt = _type == AccountType.ahorro && _gmfExempt;
      final interestRateEa = _canYield ? _rateFraction() : null;
      if (widget.isEditing) {
        await repo.updateAccountFields(
          id: widget.account!.id,
          name: _nameController.text.trim(),
          type: _type,
          institutionCode: institutionCode,
          balance: balance,
          gmfExempt: gmfExempt,
          interestRateEa: interestRateEa,
        );
      } else {
        await repo.createAccount(
          name: _nameController.text.trim(),
          type: _type,
          institutionCode: institutionCode,
          balance: balance,
          gmfExempt: gmfExempt,
          interestRateEa: interestRateEa,
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('No se pudo guardar la cuenta. Inténtalo de nuevo.'),
        ),
      );
      return;
    }

    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _archive() async {
    final ok = await _confirm(
      title: 'Archivar cuenta',
      message:
          '"${widget.account!.name}" se ocultará junto con sus movimientos. '
          'No se borra: puedes restaurarla luego desde "Archivadas".',
      confirmLabel: 'Archivar',
    );
    if (ok != true) return;
    await ref
        .read(accountRepositoryProvider)
        .archiveAccount(widget.account!.id);
    if (mounted) Navigator.of(context).pop();
  }

  Future<bool?> _confirm({
    required String title,
    required String message,
    required String confirmLabel,
  }) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = sheetBottomInset(context);

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomInset),
      child: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.isEditing ? 'Editar cuenta' : 'Nueva cuenta',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _nameController,
              decoration: const InputDecoration(labelText: 'Nombre'),
              textCapitalization: TextCapitalization.sentences,
              // Tope duro de longitud: la columna name admite máx. 60; sin esto,
              // un nombre largo (pegado) lanzaba InvalidDataException al guardar
              // y dejaba el formulario atascado (hallazgo N7).
              inputFormatters: [LengthLimitingTextInputFormatter(60)],
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Escribe un nombre' : null,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<AccountType>(
              initialValue: _type,
              decoration: const InputDecoration(labelText: 'Tipo'),
              items: [
                // tarjetaCredito se retira de la creación (N36/N37): la tarjeta
                // vive como Credit (deuda con cupo) en la pestaña Deudas.
                for (final t in AccountType.values)
                  if (t != AccountType.tarjetaCredito)
                    DropdownMenuItem(value: t, child: Text(t.label)),
              ],
              onChanged: (t) => setState(() {
                _type = t ?? _type;
                if (!_needsInstitution) _institutionCode = null;
              }),
            ),
            if (_needsInstitution) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                // Normaliza el valor: si el code guardado no está en el catálogo
                // (p. ej. tras un import/sync futuro), cae a null en vez de
                // romper el Dropdown con "exactly one item" (hallazgo N21).
                initialValue: institutionByCode(_institutionCode)?.code,
                decoration: const InputDecoration(
                  labelText: 'Entidad bancaria',
                ),
                items: [
                  for (final i in kColombianInstitutions)
                    DropdownMenuItem(value: i.code, child: Text(i.name)),
                ],
                onChanged: (c) => setState(() => _institutionCode = c),
              ),
            ],
            const SizedBox(height: 12),
            TextFormField(
              controller: _balanceController,
              decoration: const InputDecoration(
                labelText: 'Saldo actual',
                prefixText: r'$ ',
              ),
              keyboardType: const TextInputType.numberWithOptions(signed: true),
              inputFormatters: [
                ThousandsSeparatorInputFormatter(allowNegative: true),
              ],
              validator: (v) {
                final s = (v ?? '').trim();
                if (s.isEmpty) return null; // vacío = $0
                if (Money.tryParse(s, allowNegative: true) == null) {
                  return 'Saldo inválido';
                }
                return null;
              },
            ),
            if (_canYield) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _rateController,
                decoration: const InputDecoration(
                  labelText: 'Rentabilidad (opcional)',
                  suffixText: '% E.A.',
                  helperText:
                      'Si la cuenta rinde (Nu, bolsillos, CDT), te mostramos '
                      'cuánto genera al mes. Los rendimientos que te consigne '
                      'el banco anótalos como ingreso.',
                  helperMaxLines: 3,
                ),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                validator: (v) {
                  final s = (v ?? '').trim();
                  if (s.isEmpty) return null; // vacío = no rinde
                  final raw = s.replaceAll(',', '.').replaceAll('%', '');
                  final pct = double.tryParse(raw);
                  if (pct == null || pct <= 0 || pct > 50) {
                    return 'Escribe una tasa entre 0 y 50% E.A.';
                  }
                  return null;
                },
              ),
            ],
            if (_type == AccountType.ahorro) ...[
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Marcada para la exención del 4×1000'),
                subtitle: const Text(
                  'Sus débitos no pagan 4×1000 hasta 350 UVT al mes.',
                ),
                value: _gmfExempt,
                onChanged: (v) => setState(() => _gmfExempt = v),
              ),
            ],
            const SizedBox(height: 24),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? 'Guardando…' : 'Guardar cuenta'),
            ),
            if (widget.isEditing) ...[
              const SizedBox(height: 4),
              TextButton.icon(
                onPressed: _saving ? null : _archive,
                icon: const Icon(Icons.archive_outlined),
                label: const Text('Archivar cuenta'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
