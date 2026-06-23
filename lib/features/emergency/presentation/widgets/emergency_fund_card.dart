import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/theme/app_colors.dart';
import 'package:guaca/features/emergency/presentation/emergency_providers.dart';

/// Resumen del fondo de emergencia en el Inicio: barra de progreso hacia la meta
/// autocalculada (gastos esenciales × N meses). Lleva a la pantalla de detalle.
/// Siempre visible (con invitación si aún no hay datos) para ser descubrible y
/// servir de ancla al tour.
class EmergencyFundCard extends ConsumerWidget {
  final VoidCallback onSeeAll;
  const EmergencyFundCard({super.key, required this.onSeeAll});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final fund = ref.watch(emergencyFundProvider);
    final good = AppColors.incomeFor(theme.brightness);

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('Fondo de emergencia', style: theme.textTheme.titleMedium),
                TextButton(
                  onPressed: onSeeAll,
                  child: Text(fund.hasNeedData ? 'Ver' : 'Configurar'),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(left: 4, right: 8),
              child: !fund.hasNeedData
                  ? Text(
                      'Tu colchón para imprevistos. Clasifica tus gastos esenciales '
                      '(necesidades) y te calculamos cuánto conviene tener guardado.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          // Las cifras visibles ya van en el label → evitamos que
                          // el lector de pantalla las repita.
                          excludeSemantics: true,
                          label: fund.achieved
                              ? 'Fondo de emergencia completo: ${fund.months} meses '
                                  'de gastos esenciales cubiertos.'
                              : 'Fondo de emergencia: llevas ${Money(fund.currentSaved).format()} '
                                  'de ${Money(fund.target).format()}, '
                                  'te faltan ${Money(fund.remaining).format()}.',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(6),
                                child: LinearProgressIndicator(
                                  value: fund.progress,
                                  minHeight: 8,
                                  color: fund.achieved
                                      ? good
                                      : theme.colorScheme.primary,
                                  backgroundColor:
                                      theme.colorScheme.surfaceContainerHighest,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                '${Money(fund.currentSaved).format()} de '
                                '${Money(fund.target).format()}',
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                '${fund.months} meses de gastos esenciales',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 4),
                        if (fund.achieved)
                          Row(
                            children: [
                              Icon(Icons.check_circle_outline,
                                  size: 16, color: good),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  '¡Listo! Tienes ${fund.months} meses cubiertos.',
                                  style: theme.textTheme.bodySmall
                                      ?.copyWith(color: theme.colorScheme.onSurface),
                                ),
                              ),
                            ],
                          )
                        else
                          Text(
                            'Te faltan ${Money(fund.remaining).format()}. Aparta '
                            '~${Money(fund.suggestedMonthly).format()}/mes para '
                            'tenerlo en un año.',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurface,
                            ),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
