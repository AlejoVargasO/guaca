import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/debts/presentation/debt_format.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:guaca/features/reports/presentation/reports_providers.dart';

/// Tasas de referencia vigentes (usura y UVT) y la alerta de cuántas deudas
/// superan la usura. Concientización del costo del crédito (informe §2/§3).
class ReferenceRatesCard extends ConsumerWidget {
  const ReferenceRatesCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final usuraConsumo = ref.watch(usuraConsumoProvider).value;
    final usuraBajo = ref.watch(usuraBajoMontoProvider).value;
    final uvt = ref.watch(uvtProvider).value;
    final overUsura = ref.watch(debtsOverUsuraProvider);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Tasas de referencia', style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              'Topes legales vigentes en Colombia. La usura es el máximo que te '
              'pueden cobrar; pasarse es ilegal.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            if (usuraConsumo != null)
              _RateRow('Usura de consumo', formatEa(usuraConsumo)),
            if (usuraBajo != null)
              _RateRow('Usura de bajo monto', formatEa(usuraBajo)),
            if (uvt != null) _RateRow('UVT', Money(uvt.round()).format()),
            if (overUsura > 0) ...[
              const SizedBox(height: 12),
              _OverUsuraAlert(count: overUsura),
            ],
          ],
        ),
      ),
    );
  }
}

class _RateRow extends StatelessWidget {
  final String label;
  final String value;
  const _RateRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Text(
            value,
            style: theme.textTheme.bodyLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _OverUsuraAlert extends StatelessWidget {
  final int count;
  const _OverUsuraAlert({required this.count});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final danger = theme.brightness == Brightness.dark
        ? const Color(0xFFEF9A9A)
        : const Color(0xFFC62828);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: danger.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(Icons.report_problem_outlined, size: 18, color: danger),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              count == 1
                  ? '1 de tus deudas supera la usura.'
                  : '$count de tus deudas superan la usura.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
