import 'package:flutter/material.dart';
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
  late AccountType _type;
  String? _institutionCode;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final a = widget.account;
    _nameController = TextEditingController(text: a?.name ?? '');
    _balanceController = TextEditingController(
      text: a != null ? groupThousands(a.balance) : '',
    );
    _type = a?.type ?? AccountType.efectivo;
    _institutionCode = a?.institutionCode;
  }

  /// La tarjeta de crédito es un pasivo: el saldo que se registra es lo que se
  /// debe. Cambiamos el rótulo para que quede clarísimo.
  bool get _isCard => _type == AccountType.tarjetaCredito;

  /// Estos tipos sí pertenecen a una institución; el efectivo y "otro", no.
  bool get _needsInstitution =>
      _type == AccountType.cuentaBancaria ||
      _type == AccountType.billetera ||
      _type == AccountType.ahorro ||
      _type == AccountType.tarjetaCredito;

  @override
  void dispose() {
    _nameController.dispose();
    _balanceController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;

    // Saldo vacío = 0; si hay texto, el validator ya garantizó que parsea.
    final balance = _balanceController.text.trim().isEmpty
        ? 0
        : (Money.tryParse(_balanceController.text, allowNegative: true)?.pesos ??
            0);

    // Cambiar el TIPO de/hacia "tarjeta de crédito" cruza la frontera
    // activo/pasivo: el mismo número pasa a sumar o a restar del patrimonio
    // (signedBalance lo niega para las tarjetas). Avisamos aunque no se haya
    // tocado el saldo, porque el efecto sobre "Tu dinero" se duplica en silencio
    // (hallazgo N11).
    final crossedCardBoundary = widget.isEditing &&
        (widget.account!.type == AccountType.tarjetaCredito) != _isCard;
    if (crossedCardBoundary && balance != 0) {
      final ok = await _confirm(
        title: _isCard ? 'Convertir en deuda' : 'Convertir en saldo a favor',
        message: _isCard
            ? 'Vas a marcarla como tarjeta de crédito: ${Money(balance).format()} '
                'pasará a contar como DEUDA (se resta de tu dinero). ¿Continuar?'
            : 'Vas a marcarla como ${_type.label.toLowerCase()}: '
                '${Money(balance).format()} pasará a contar como dinero A FAVOR '
                '(se suma a tu dinero). ¿Continuar?',
        confirmLabel: 'Sí, cambiar',
      );
      if (ok != true) return;
    }

    // Editar el saldo a mano no recalcula los movimientos: avisamos para que el
    // usuario sepa que va a desacoplar el saldo de su historial. (Si ya cruzó la
    // frontera de tarjeta, ese aviso ya cubrió el cambio de efecto.)
    if (widget.isEditing &&
        balance != widget.account!.balance &&
        !crossedCardBoundary) {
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
      if (widget.isEditing) {
        await repo.updateAccountFields(
          id: widget.account!.id,
          name: _nameController.text.trim(),
          type: _type,
          institutionCode: institutionCode,
          balance: balance,
        );
      } else {
        await repo.createAccount(
          name: _nameController.text.trim(),
          type: _type,
          institutionCode: institutionCode,
          balance: balance,
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
            content: Text('No se pudo guardar la cuenta. Inténtalo de nuevo.')),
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
    await ref.read(accountRepositoryProvider).archiveAccount(widget.account!.id);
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
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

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
                for (final t in AccountType.values)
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
                decoration: const InputDecoration(labelText: 'Entidad bancaria'),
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
              decoration: InputDecoration(
                labelText: _isCard ? '¿Cuánto debes?' : 'Saldo actual',
                prefixText: r'$ ',
                helperText: _isCard
                    ? 'Es una deuda: se resta de tu dinero.'
                    : null,
              ),
              keyboardType: const TextInputType.numberWithOptions(signed: true),
              inputFormatters: [
                ThousandsSeparatorInputFormatter(allowNegative: !_isCard),
              ],
              validator: (v) {
                final s = (v ?? '').trim();
                if (s.isEmpty) return null; // vacío = $0
                if (Money.tryParse(s, allowNegative: !_isCard) == null) {
                  return 'Saldo inválido';
                }
                return null;
              },
            ),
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
