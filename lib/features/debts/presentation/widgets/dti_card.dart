import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/money/money_input.dart';
import 'package:guaca/features/debts/domain/dti.dart';
import 'package:guaca/features/debts/presentation/debt_format.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';

/// Tarjeta del KPI de DTI (relación cuota/ingreso) con semáforo 30/40. Si no se
/// conoce el ingreso, invita a fijarlo en vez de mostrar un 0 engañoso.
class DtiCard extends ConsumerWidget {
  const DtiCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final dti = ref.watch(dtiStatusProvider);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Tu nivel de endeudamiento (DTI)',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                IconButton(
                  tooltip: 'Editar ingreso',
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  onPressed: () => showIncomeEditor(context, ref),
                ),
              ],
            ),
            if (dti == null)
              _NoIncome(onSet: () => showIncomeEditor(context, ref))
            else
              _DtiBody(dti: dti),
          ],
        ),
      ),
    );
  }
}

class _NoIncome extends StatelessWidget {
  final VoidCallback onSet;
  const _NoIncome({required this.onSet});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 4),
        Text(
          'Para calcular qué parte de tu ingreso se va en deudas, registra tus '
          'ingresos del mes o fija tu ingreso mensual a mano.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        FilledButton.tonalIcon(
          onPressed: onSet,
          icon: const Icon(Icons.add),
          label: const Text('Fijar mi ingreso'),
        ),
      ],
    );
  }
}

class _DtiBody extends StatelessWidget {
  final DtiStatus dti;
  const _DtiBody({required this.dti});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = dti.level.colorFor(theme.brightness);
    final pct = dti.displayPercent;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 4),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Text(
              '$pct%',
              style: theme.textTheme.displaySmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(width: 12),
            Icon(dti.level.icon, color: color, size: 20),
            const SizedBox(width: 4),
            Text(
              dti.level.label,
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.onSurface,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: dti.progress,
            minHeight: 8,
            color: color,
            backgroundColor: theme.colorScheme.surfaceContainerHighest,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          'De ${dti.monthlyIncome.format()} al mes, ${dti.monthlyDebtPayments.format()} '
          'se van en pagos de deuda.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          dti.incomeIsManual
              ? 'Ingreso fijado a mano'
              : 'Ingreso estimado de tus movimientos',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

/// Abre el diálogo para fijar/limpiar el ingreso mensual manual.
Future<void> showIncomeEditor(BuildContext context, WidgetRef ref) {
  return showDialog<void>(
    context: context,
    builder: (_) => const _IncomeEditorDialog(),
  );
}

/// Diálogo del ingreso manual. Es un widget propio (dueño del controller, que
/// libera en dispose) en vez de un controller suelto en una función: liberarlo
/// a mano tras cerrar el diálogo corrompe el árbol de widgets.
class _IncomeEditorDialog extends ConsumerStatefulWidget {
  const _IncomeEditorDialog();

  @override
  ConsumerState<_IncomeEditorDialog> createState() =>
      _IncomeEditorDialogState();
}

class _IncomeEditorDialogState extends ConsumerState<_IncomeEditorDialog> {
  late final TextEditingController _controller;
  late final bool _hasManual;

  @override
  void initState() {
    super.initState();
    final income = ref.read(monthlyIncomeProvider);
    _hasManual = income.isManual;
    // Con puntos de miles, como TODO campo de dinero de la app (era el único
    // sin el formatter central; 7 dígitos sin separar invitan a errores de
    // orden de magnitud — auditoría final M17).
    _controller = TextEditingController(
      text: income.amount == null ? '' : groupThousands(income.amount!),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Mi ingreso mensual'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Tu ingreso neto al mes. Lo usamos para calcular tu DTI.',
            style: TextStyle(fontSize: 13),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _controller,
            autofocus: true,
            decoration: const InputDecoration(
              prefixText: r'$ ',
              labelText: 'Ingreso mensual',
            ),
            keyboardType: TextInputType.number,
            inputFormatters: [ThousandsSeparatorInputFormatter()],
          ),
        ],
      ),
      actions: [
        if (_hasManual)
          TextButton(
            onPressed: () async {
              await ref
                  .read(settingsRepositoryProvider)
                  .clearManualMonthlyIncome();
              if (context.mounted) Navigator.of(context).pop();
            },
            child: const Text('Usar el estimado'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () async {
            final pesos = int.tryParse(
              _controller.text.replaceAll(RegExp(r'[^0-9]'), ''),
            );
            if (pesos != null && pesos > 0) {
              await ref
                  .read(settingsRepositoryProvider)
                  .setManualMonthlyIncome(pesos);
            }
            if (context.mounted) Navigator.of(context).pop();
          },
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}
