import 'package:flutter/material.dart';
import 'package:guaca/features/recurring/presentation/recurring_providers.dart';

/// Resumen de "Pagos fijos" en el Inicio: cuánto de gasto queda pendiente este
/// mes y la **previsión calmada** (lo que te queda tras esos fijos). Lleva a la
/// pantalla de gestión. Siempre visible (aun sin reglas) para que sea
/// descubrible y sirva de ancla al tour de bienvenida.
class RecurringSummaryCard extends StatelessWidget {
  final RecurringHighlight highlight;
  final VoidCallback onSeeAll;

  const RecurringSummaryCard({
    super.key,
    required this.highlight,
    required this.onSeeAll,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final hasRules = highlight.totalActive > 0;
    final pendingCount = highlight.pendingCount;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Pagos fijos', style: theme.textTheme.titleMedium),
                TextButton(
                  onPressed: onSeeAll,
                  child: Text(hasRules ? 'Ver' : 'Crear'),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 4, right: 8),
              child: !hasRules
                  ? Text(
                      'Programa tus pagos e ingresos que se repiten (arriendo, '
                      'nómina, suscripciones) y te avisamos antes de que venzan.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          pendingCount == 0
                              ? 'Sin pagos pendientes este mes'
                              : 'Pendiente este mes',
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        if (pendingCount > 0) ...[
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              highlight.pendingExpense.format(),
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                          Text(
                            pendingCount == 1
                                ? '1 pago por vencer'
                                : '$pendingCount pagos por vencer',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Te quedan ~${highlight.forecast.format()} tras tus fijos.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                        ],
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
