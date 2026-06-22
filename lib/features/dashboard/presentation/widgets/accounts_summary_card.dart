import 'package:flutter/material.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/accounts/presentation/account_format.dart';

/// Resumen compacto de cuentas en el Dashboard: muestra hasta [_maxVisible]
/// cuentas con su saldo y un acceso "Ver todas" que lleva a la pestaña Cuentas.
/// No repite el saldo total (ese es el número héroe de arriba).
///
/// Cada fila es tocable (igual que en la pestaña Cuentas y que el feed de
/// movimientos) para que el gesto "tocar para ver más" sea consistente.
class AccountsSummaryCard extends StatelessWidget {
  final List<Account> accounts;

  /// Ir a la pestaña Cuentas (botón "Ver todas" y al tocar una fila).
  final VoidCallback onSeeAll;

  /// Abrir el formulario para crear una cuenta (estado vacío).
  final VoidCallback onAddAccount;

  const AccountsSummaryCard({
    super.key,
    required this.accounts,
    required this.onSeeAll,
    required this.onAddAccount,
  });

  static const _maxVisible = 4;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final visible = accounts.take(_maxVisible).toList();
    final hiddenCount = accounts.length - visible.length;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _Header(
              title: 'Tus cuentas',
              actionLabel: accounts.isEmpty ? null : 'Ver todas',
              onAction: onSeeAll,
            ),
            if (accounts.isEmpty)
              _EmptyHint(onAdd: onAddAccount)
            else ...[
              for (final account in visible)
                _AccountLine(account: account, onTap: onSeeAll),
              if (hiddenCount > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 8, left: 4),
                  child: Text(
                    'y $hiddenCount más',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Encabezado reutilizable de las tarjetas del Dashboard: título + acción
/// opcional alineada a la derecha.
class _Header extends StatelessWidget {
  final String title;
  final String? actionLabel;
  final VoidCallback onAction;

  const _Header({
    required this.title,
    required this.actionLabel,
    required this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(title, style: theme.textTheme.titleMedium),
        if (actionLabel != null)
          TextButton(onPressed: onAction, child: Text(actionLabel!)),
      ],
    );
  }
}

/// Una fila de cuenta: avatar de su institución, nombre y saldo. Tocable.
class _AccountLine extends StatelessWidget {
  final Account account;
  final VoidCallback onTap;

  const _AccountLine({required this.account, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Tarjeta de crédito = pasivo: se muestra como deuda (negativo), igual que
    // en la pestaña Cuentas y en el saldo total.
    final balance = Money(signedBalance(account));

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        child: Row(
          children: [
            AccountAvatar(account: account, radius: 16, iconSize: 18),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                account.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyLarge,
              ),
            ),
            const SizedBox(width: 8),
            // El saldo también acota su ancho: con montos enormes el nombre cede
            // (ellipsis) y el saldo no debe desbordar la fila.
            Flexible(
              child: Text(
                balance.format(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.end,
                style: theme.textTheme.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: balance.isNegative ? theme.colorScheme.error : null,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Mensaje cuando todavía no hay cuentas, con un empujón para crear la primera.
class _EmptyHint extends StatelessWidget {
  final VoidCallback onAdd;

  const _EmptyHint({required this.onAdd});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Aún no tienes cuentas. Agrega tu efectivo, bancos y billeteras para ver tu plata aquí.',
            style: theme.textTheme.bodyMedium
                ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            onPressed: onAdd,
            icon: const Icon(Icons.add),
            label: const Text('Agregar cuenta'),
          ),
        ],
      ),
    );
  }
}
