import 'package:flutter/material.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/transactions/domain/month_summary.dart';

/// El número héroe del Dashboard: **lo que hay en las cuentas** (los activos).
/// Debajo, cuando hay deudas, el desglose honesto — "Deudas −$X · Neto $Y" —
/// y la línea del flujo del mes.
///
/// Antes el número grande era el NETO (activos − deudas): con más deuda que
/// plata quedaba un negativo enorme que desanimaba sin explicar nada (pedido
/// del 1er tester). El neto no se esconde: baja a la línea de desglose, y
/// sigue siendo la cifra que persiste la curva de patrimonio de Reportes.
///
/// Usa `primaryContainer`/`onPrimaryContainer` del tema: Material 3 garantiza el
/// contraste en claro y oscuro, así que es accesible sin afinar colores a mano.
class BalanceHero extends StatelessWidget {
  /// Suma de las cuentas activas (el número grande).
  final Money accounts;

  /// Deuda total (créditos + pendiente de compras a cuotas). Si es 0 la línea
  /// de desglose no aparece (usuario sin deudas: tarjeta limpia).
  final Money debt;

  final MonthSummary month;

  /// El resumen del mes aún está cargando (primer frame en arranque frío). Sin
  /// esto, el hero pintaba un falso "Sin movimientos" sobre datos que aún no
  /// llegaban (hallazgo N34).
  final bool loading;

  /// El TOTAL aún está cargando (alguna de sus tres fuentes — cuentas, créditos,
  /// planes — no ha emitido): mostrar un número sería un parcial inflado
  /// (diferido de N36/N37 E4). Se pinta un guion con semántica de carga.
  final bool balanceLoading;

  const BalanceHero({
    super.key,
    required this.accounts,
    required this.debt,
    required this.month,
    this.loading = false,
    this.balanceLoading = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final onContainer = theme.colorScheme.onPrimaryContainer;
    final net = Money(accounts.pesos - debt.pesos);

    return Card(
      color: theme.colorScheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tu dinero',
              style: theme.textTheme.labelLarge?.copyWith(color: onContainer),
            ),
            const SizedBox(height: 6),
            // El número héroe es EL dato primario: ante saldos grandes o fuente
            // escalada, lo reducimos (FittedBox) en vez de truncar dígitos.
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              // semanticsLabel del propio Text (no un Semantics envolvente):
              // REEMPLAZA los guiones para el lector en vez de concatenarse
              // con ellos (review F3).
              child: Text(
                balanceLoading ? '— — —' : accounts.format(),
                semanticsLabel: balanceLoading ? 'Cargando tu dinero' : null,
                style: theme.textTheme.displaySmall?.copyWith(
                  fontWeight: FontWeight.bold,
                  color: balanceLoading
                      ? onContainer.withValues(alpha: 0.55)
                      : onContainer,
                ),
              ),
            ),
            // Desglose de deudas + neto: solo cuando hay deuda y las fuentes ya
            // cargaron (con carga a medias sería un desglose falso).
            if (!balanceLoading && debt.pesos != 0) ...[
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  'Deudas −${debt.format()}  ·  '
                  'Neto ${net.isNegative ? '−' : ''}${net.abs.format()}',
                  semanticsLabel:
                      'Deudas: ${debt.format()}. '
                      'Neto: ${net.isNegative ? 'menos ' : ''}${net.abs.format()}.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: onContainer.withValues(alpha: 0.85),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 12),
            _MonthHint(month: month, color: onContainer, loading: loading),
          ],
        ),
      ),
    );
  }
}

/// Línea de apoyo: "Este mes: +$X" con flecha. Si no hubo movimientos, lo dice
/// con palabras (no deja un "$0" frío y ambiguo).
class _MonthHint extends StatelessWidget {
  final MonthSummary month;
  final Color color;
  final bool loading;

  const _MonthHint({
    required this.month,
    required this.color,
    this.loading = false,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final net = month.net;
    final noMovement = month.income.isZero && month.expense.isZero;

    // Mientras carga no afirmamos "sin movimientos" (sería falso si aún no
    // llegan los datos): mostramos un texto neutro de carga (N34).
    if (loading) {
      return Text(
        'Cargando este mes…',
        style: theme.textTheme.bodyMedium?.copyWith(
          color: color.withValues(alpha: 0.7),
        ),
      );
    }

    if (noMovement) {
      return Text(
        'Sin movimientos aún este mes',
        style: theme.textTheme.bodyMedium?.copyWith(color: color),
      );
    }

    final (icon, sign) = switch (net) {
      _ when net.isPositive => (Icons.trending_up, '+'),
      _ when net.isNegative => (Icons.trending_down, '−'),
      _ => (Icons.trending_flat, ''),
    };

    return Row(
      children: [
        Icon(icon, size: 18, color: color),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            'Este mes: $sign${net.abs.format()}',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
