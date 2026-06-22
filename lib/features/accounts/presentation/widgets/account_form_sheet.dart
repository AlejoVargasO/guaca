import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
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
    _balanceController =
        TextEditingController(text: a != null ? a.balance.toString() : '');
    _type = a?.type ?? AccountType.efectivo;
    _institutionCode = a?.institutionCode;
  }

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
    setState(() => _saving = true);

    final balance = int.tryParse(
          _balanceController.text.replaceAll(RegExp(r'[^0-9-]'), ''),
        ) ??
        0;
    final institutionCode = _needsInstitution ? _institutionCode : null;
    final repo = ref.read(accountRepositoryProvider);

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

    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _archive() async {
    await ref.read(accountRepositoryProvider).archiveAccount(widget.account!.id);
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
                initialValue: _institutionCode,
                decoration: const InputDecoration(labelText: 'Institución'),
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
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'[0-9-]')),
              ],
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
