import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:guaca/features/reports/domain/subscription_detector.dart';
import 'package:guaca/features/reports/presentation/subscription_providers.dart';

/// Cuántos sospechosos muestra la tarjeta como máximo (los más caros primero):
/// una lista kilométrica en Reportes no sería calmada; el resto se anuncia
/// como "y N más" y aflora a medida que se revisan los primeros.
const _maxRows = 5;

/// Tarjeta calmada de **posibles suscripciones** (Oleada 2, slice 5): cobros
/// que se repiten cada mes con monto estable. Solo pregunta "¿todavía las
/// usas?" — sin rojo ni culpa; cada fila se descarta con "Ya la revisé" (con
/// "Deshacer" en un SnackBar: un mis-tap no silencia nada para siempre). Si no
/// hay sospechosos, la tarjeta no aparece.
class SubscriptionsCard extends ConsumerWidget {
  const SubscriptionsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final suspects = ref.watch(subscriptionSuspectsProvider);
    if (suspects.isEmpty) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final overflow = suspects.length - _maxRows;
    // El separador de 12 va DENTRO (abajo): cuando no hay sospechosos la
    // tarjeta se encoge a nada y no deja un hueco doble en Reportes.
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Posibles suscripciones',
                  style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                'Se repiten cada mes con monto estable. ¿Todavía las usas?',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 4),
              for (final s in suspects.take(_maxRows))
                _SuspectRow(suspect: s),
              if (overflow > 0)
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 8),
                  child: Text(
                    overflow == 1 ? 'y 1 más' : 'y $overflow más',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SuspectRow extends ConsumerWidget {
  final SubscriptionSuspect suspect;

  const _SuspectRow({required this.suspect});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(suspect.name, style: theme.textTheme.bodyLarge),
              Text(
                '~${Money(suspect.typicalAmount).format()}/mes · '
                'lleva ${suspect.monthsSeen} meses',
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        TextButton(
          onPressed: () => _dismiss(context, ref),
          child: Text(
            'Ya la revisé',
            // Con lector de pantalla, N botones "Ya la revisé" idénticos no
            // dicen cuál descartan (review): el label lleva el nombre.
            semanticsLabel: 'Ya revisé ${suspect.name}',
          ),
        ),
      ],
    );
  }

  Future<void> _dismiss(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(settingsRepositoryProvider);
    // El messenger se captura ANTES del await (el context puede morir).
    final messenger = ScaffoldMessenger.of(context);
    await repo.dismissSubscription(suspect.key);
    messenger.showSnackBar(
      SnackBar(
        content: Text('"${suspect.name}" no se volverá a sugerir.'),
        action: SnackBarAction(
          label: 'Deshacer',
          onPressed: () => repo.undismissSubscription(suspect.key),
        ),
      ),
    );
  }
}
