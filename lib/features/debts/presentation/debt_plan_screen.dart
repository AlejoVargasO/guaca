import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/money/money_input.dart';
import 'package:guaca/features/debts/domain/payoff_strategy.dart';
import 'package:guaca/features/debts/presentation/debt_format.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:guaca/features/debts/presentation/widgets/dti_card.dart';

/// Pantalla "Plan para salir de deudas": el cerebro del diferenciador.
/// DTI + comparador de estrategias con rollover + simuladores what-if.
///
/// Las simulaciones se calculan en línea (son aritmética entera y el número de
/// deudas es pequeño). Guardamos los tres "mandos" en el State y cada tarjeta
/// recibe ya calculado lo que muestra.
class DebtPlanScreen extends ConsumerStatefulWidget {
  const DebtPlanScreen({super.key});

  @override
  ConsumerState<DebtPlanScreen> createState() => _DebtPlanScreenState();
}

class _DebtPlanScreenState extends ConsumerState<DebtPlanScreen> {
  static const _extraSteps = [0, 50000, 100000, 200000, 500000];

  @override
  Widget build(BuildContext context) {
    final debts = ref.watch(planDebtsProvider);
    // Los mandos viven en un provider compartido con Reportes (H8): así el
    // burndown de Reportes refleja exactamente este plan.
    final settings = ref.watch(planSettingsProvider);
    final notifier = ref.read(planSettingsProvider.notifier);

    return Scaffold(
      appBar: AppBar(title: const Text('Plan para salir de deudas')),
      body: debts.isEmpty
          ? const _EmptyPlan()
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                const DtiCard(),
                const SizedBox(height: 16),
                _ExtraSelector(
                  extra: settings.extra,
                  steps: _extraSteps,
                  onChanged: notifier.setExtra,
                ),
                const SizedBox(height: 12),
                _StrategySelector(
                  strategy: settings.strategy,
                  onChanged: notifier.setStrategy,
                ),
                const SizedBox(height: 12),
                _StrategyComparison(
                  debts: debts,
                  extra: settings.extra,
                  selected: settings.strategy,
                  onSelect: notifier.setStrategy,
                ),
                const SizedBox(height: 24),
                Text(
                  'Simuladores',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                _TargetDateCard(
                  debts: debts,
                  targetMonths: settings.targetMonths,
                  strategy: settings.strategy,
                  onChanged: notifier.setTargetMonths,
                ),
                const SizedBox(height: 12),
                _LumpSumCard(
                  debts: debts,
                  extra: settings.extra,
                  lump: settings.lumpSum,
                  strategy: settings.strategy,
                  onChanged: notifier.setLump,
                ),
              ],
            ),
    );
  }
}

/// Selector de la estrategia que el usuario sigue. La eligen los simuladores y el
/// burndown de Reportes; el comparador de abajo siempre muestra ambas.
class _StrategySelector extends StatelessWidget {
  final PayoffStrategy strategy;
  final ValueChanged<PayoffStrategy> onChanged;
  const _StrategySelector({required this.strategy, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return SegmentedButton<PayoffStrategy>(
      segments: [
        for (final s in PayoffStrategy.values)
          ButtonSegment(value: s, label: Text(s.label), icon: Icon(s.icon)),
      ],
      selected: {strategy},
      onSelectionChanged: (s) => onChanged(s.first),
    );
  }
}

/// Selector del pago extra mensual con chips rápidos y campo libre.
class _ExtraSelector extends StatelessWidget {
  final int extra;
  final List<int> steps;
  final ValueChanged<int> onChanged;
  const _ExtraSelector({
    required this.extra,
    required this.steps,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isCustom = !steps.contains(extra);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '¿Cuánto puedes abonar de más cada mes?',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'Sobre los mínimos. Es lo que acelera tu salida de deudas.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              children: [
                for (final s in steps)
                  ChoiceChip(
                    label: Text(
                      s == 0 ? 'Solo mínimos' : '+${Money(s).format()}',
                    ),
                    selected: extra == s,
                    onSelected: (_) => onChanged(s),
                  ),
                // Si el extra es un monto fuera de la lista, muéstralo como chip
                // seleccionado para que el estado activo nunca quede en blanco.
                if (isCustom)
                  ChoiceChip(
                    label: Text('+${Money(extra).format()}'),
                    selected: true,
                    onSelected: (_) {},
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                icon: const Icon(Icons.edit, size: 18),
                label: const Text('Otro monto'),
                onPressed: () async {
                  final v = await _promptPesos(
                    context,
                    'Pago extra al mes',
                    extra,
                  );
                  if (v != null) onChanged(v);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Comparador lado a lado: bola de nieve vs avalancha, ambos con el extra actual,
/// y el contraste contra pagar solo los mínimos.
class _StrategyComparison extends StatelessWidget {
  final List<PlanDebt> debts;
  final int extra;
  final PayoffStrategy selected;
  final ValueChanged<PayoffStrategy> onSelect;
  const _StrategyComparison({
    required this.debts,
    required this.extra,
    required this.selected,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final baseline = minimumOnlyBaseline(debts);
    final plans = {
      for (final s in PayoffStrategy.values)
        s: simulatePayoffStrategy(
          debts: debts,
          strategy: s,
          extraPerMonth: extra,
        ),
    };
    // Con pocas deudas es normal que ambas estrategias ordenen IGUAL (la más
    // pequeña es también la más costosa) y den el mismo resultado: decirlo
    // evita que el selector parezca "muerto" (hallazgo del 1er tester).
    final values = plans.values.toList();
    final identicalResults = values.every(
      (p) =>
          p.feasible == values.first.feasible &&
          p.totalMonths == values.first.totalMonths &&
          p.totalInterest == values.first.totalInterest,
    );

    return Column(
      children: [
        if (identicalResults && debts.length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              children: [
                Icon(
                  Icons.info_outline,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Con tus deudas de hoy, ambas estrategias dan el mismo '
                    'resultado (el orden de pago coincide). La diferencia '
                    'aparece cuando la deuda más pequeña no es la más costosa.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        for (final s in PayoffStrategy.values)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _StrategyCard(
              plan: plans[s]!,
              baseline: baseline,
              selected: s == selected,
              onTap: () => onSelect(s),
            ),
          ),
      ],
    );
  }
}

class _StrategyCard extends StatelessWidget {
  final StrategyPlan plan;
  final MinimumOnlyBaseline baseline;

  /// ¿Es la estrategia elegida arriba? Borde e insignia "Tu plan": sin esto,
  /// cambiar el selector no producía NINGÚN cambio visible aquí.
  final bool selected;
  final VoidCallback onTap;
  const _StrategyCard({
    required this.plan,
    required this.baseline,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strategy = plan.strategy;

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: selected
            ? BorderSide(color: theme.colorScheme.primary, width: 2)
            : BorderSide.none,
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(strategy.icon, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          strategy.label,
                          style: theme.textTheme.titleMedium,
                        ),
                        Text(
                          strategy.tagline,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (selected)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'Tu plan',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
              const Divider(height: 24),
              if (!plan.feasible)
                _InfeasibleNote(monthlyBudget: plan.monthlyBudget)
              else ...[
                _MetricRow(
                  icon: Icons.event_available,
                  label: 'Libre de deudas',
                  value:
                      '${formatMonths(plan.totalMonths!)} · ${freeDateLabel(plan.totalMonths!)}',
                ),
                const SizedBox(height: 8),
                _MetricRow(
                  icon: Icons.percent,
                  label: 'Intereses que pagarías',
                  value: Money(plan.totalInterest).format(),
                ),
                const SizedBox(height: 12),
                _SavingsNote(plan: plan, baseline: baseline),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _MetricRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  const _MetricRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // La etiqueta va con su ancho natural y es el VALOR el que flexa (con
    // wrap alineado a la derecha): antes era al revés y un valor largo
    // ("2 años y 3 meses · septiembre de 2028") estrangulaba la etiqueta a
    // ancho cero — "Libre de deudas" se veía vertical, letra por letra
    // (hallazgo del 1er tester).
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: 8),
        Text(
          label,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: theme.textTheme.bodyLarge?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

/// Mensaje de ahorro respecto a pagar solo los mínimos.
class _SavingsNote extends StatelessWidget {
  final StrategyPlan plan;
  final MinimumOnlyBaseline baseline;
  const _SavingsNote({required this.plan, required this.baseline});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final green = theme.brightness == Brightness.dark
        ? const Color(0xFF81C784)
        : const Color(0xFF2E7D32);

    String text;
    if (baseline.anyNeverPays) {
      text =
          'Pagando solo los mínimos, algunas de tus deudas no se acabarían. '
          'Este plan sí las salda.';
    } else {
      final savedInterest = baseline.totalInterest - plan.totalInterest;
      final savedMonths = (baseline.totalMonths ?? 0) - plan.totalMonths!;
      if (savedInterest <= 0 && savedMonths <= 0) {
        text =
            'Igual que pagar solo los mínimos: sube el pago extra para ahorrar.';
      } else {
        final parts = <String>[];
        if (savedInterest > 0) {
          parts.add('ahorras ${Money(savedInterest).format()} en intereses');
        }
        if (savedMonths > 0) {
          parts.add('sales ${formatMonths(savedMonths)} antes');
        }
        text = 'Frente a pagar solo los mínimos, ${parts.join(' y ')}.';
      }
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.savings_outlined, size: 18, color: green),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(color: green),
          ),
        ),
      ],
    );
  }
}

class _InfeasibleNote extends StatelessWidget {
  final int monthlyBudget;
  const _InfeasibleNote({required this.monthlyBudget});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final danger = theme.brightness == Brightness.dark
        ? const Color(0xFFEF9A9A)
        : const Color(0xFFC62828);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.report_problem_outlined, size: 18, color: danger),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Con ${Money(monthlyBudget).format()} al mes estas deudas no se '
            'terminan (el interés se come el abono). Sube el pago extra.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurface,
            ),
          ),
        ),
      ],
    );
  }
}

/// What-if fecha → pago: el usuario elige un plazo y ve el extra necesario.
class _TargetDateCard extends StatelessWidget {
  final List<PlanDebt> debts;
  final int targetMonths;
  final PayoffStrategy strategy;
  final ValueChanged<int> onChanged;
  const _TargetDateCard({
    required this.debts,
    required this.targetMonths,
    required this.strategy,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final needed = extraNeededForMonths(
      debts: debts,
      strategy: strategy,
      targetMonths: targetMonths,
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '¿Para cuándo quieres estar libre?',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${formatMonths(targetMonths)} · ${freeDateLabel(targetMonths)}',
                    style: theme.textTheme.bodyLarge,
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: 'Menos meses',
                  onPressed: targetMonths > 1
                      ? () => onChanged(targetMonths - 1)
                      : null,
                  icon: const Icon(Icons.remove),
                ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: 'Más meses',
                  onPressed: targetMonths < 600
                      ? () => onChanged(targetMonths + 1)
                      : null,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: needed == null
                  ? Text(
                      'Ni pagándolo todo de una se logra en ese plazo. Dale un '
                      'poco más de tiempo.',
                      style: theme.textTheme.bodyMedium,
                    )
                  : RichText(
                      text: TextSpan(
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurface,
                        ),
                        children: [
                          const TextSpan(text: 'Necesitas abonar '),
                          TextSpan(
                            text: needed.isZero
                                ? 'nada extra'
                                : '${needed.format()} extra',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          TextSpan(
                            text: ' al mes (${strategy.label.toLowerCase()}).',
                          ),
                        ],
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// What-if abono único: cuánto adelanta un pago grande hoy.
class _LumpSumCard extends StatelessWidget {
  final List<PlanDebt> debts;
  final int extra;
  final int lump;
  final PayoffStrategy strategy;
  final ValueChanged<int> onChanged;
  const _LumpSumCard({
    required this.debts,
    required this.extra,
    required this.lump,
    required this.strategy,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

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
                    '¿Y si das un abono único hoy?',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                TextButton(
                  onPressed: () async {
                    final v = await _promptPesos(
                      context,
                      'Abono único de hoy',
                      lump,
                    );
                    if (v != null) onChanged(v);
                  },
                  child: Text(lump == 0 ? 'Probar' : Money(lump).format()),
                ),
              ],
            ),
            if (lump > 0) ...[
              const SizedBox(height: 8),
              // Solo aquí (lump > 0) corremos las simulaciones del abono.
              _LumpImpact(
                base: simulatePayoffStrategy(
                  debts: debts,
                  strategy: strategy,
                  extraPerMonth: extra,
                ),
                withLump: simulatePayoffStrategy(
                  debts: debts,
                  strategy: strategy,
                  extraPerMonth: extra,
                  lumpSum: lump,
                ),
                lump: lump,
                strategy: strategy,
              ),
            ] else ...[
              const SizedBox(height: 4),
              Text(
                'Simula una prima, un ahorro o un dinero extra abonado de una vez.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LumpImpact extends StatelessWidget {
  final StrategyPlan base;
  final StrategyPlan withLump;
  final int lump;
  final PayoffStrategy strategy;
  const _LumpImpact({
    required this.base,
    required this.withLump,
    required this.lump,
    required this.strategy,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    // Solo comparamos meses/intereses cuando ambos planes terminan.
    if (!base.feasible || !withLump.feasible) {
      return Text(
        'Un abono de ${Money(lump).format()} reduce tu saldo de inmediato. Sube '
        'también el pago extra para que el plan termine.',
        style: theme.textTheme.bodyMedium,
      );
    }
    final monthsSaved = base.totalMonths! - withLump.totalMonths!;
    final interestSaved = base.totalInterest - withLump.totalInterest;
    final parts = <String>[];
    if (monthsSaved > 0) parts.add('sales ${formatMonths(monthsSaved)} antes');
    if (interestSaved > 0) {
      parts.add('te ahorras ${Money(interestSaved).format()} en intereses');
    }
    final strat = strategy.label.toLowerCase();
    return Text(
      parts.isEmpty
          ? 'Con tu plan actual ($strat), este abono no cambia el plazo.'
          : 'Con ${Money(lump).format()} hoy ($strat), ${parts.join(' y ')}.',
      style: theme.textTheme.bodyMedium,
    );
  }
}

class _EmptyPlan extends StatelessWidget {
  const _EmptyPlan();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.flag_outlined,
              size: 64,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              'Aún no hay deudas que planear',
              style: theme.textTheme.titleMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Cuando registres tarjetas, préstamos o gota a gota que debas, aquí '
              'verás tu plan para salir: estrategias, fecha de libertad y qué pasa '
              'si abonas de más.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

/// Diálogo simple para capturar un monto en pesos, con valor inicial. Usa un
/// StatefulWidget que es dueño del controller y lo libera en su dispose (la
/// forma segura: liberarlo a mano tras cerrar el diálogo corrompe el árbol).
Future<int?> _promptPesos(BuildContext context, String title, int initial) {
  return showDialog<int>(
    context: context,
    builder: (dialogContext) => _AmountDialog(title: title, initial: initial),
  );
}

class _AmountDialog extends StatefulWidget {
  final String title;
  final int initial;
  const _AmountDialog({required this.title, required this.initial});

  @override
  State<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<_AmountDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.initial == 0 ? '' : groupThousands(widget.initial),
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
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(
          prefixText: r'$ ',
          labelText: 'Monto',
        ),
        keyboardType: TextInputType.number,
        inputFormatters: [ThousandsSeparatorInputFormatter()],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(context).pop(moneyOrZero(_controller.text)),
          child: const Text('Aceptar'),
        ),
      ],
    );
  }
}
