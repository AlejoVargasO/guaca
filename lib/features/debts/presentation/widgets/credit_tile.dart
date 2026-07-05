import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/accounts/domain/institution.dart';
import 'package:guaca/features/debts/domain/credit_utilization.dart';
import 'package:guaca/features/debts/domain/installment_plan.dart';
import 'package:guaca/features/debts/domain/payoff_time.dart';
import 'package:guaca/features/debts/domain/usura_status.dart';
import 'package:guaca/features/debts/presentation/debt_format.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:guaca/features/debts/presentation/widgets/installment_plans_section.dart';

/// Tarjeta de un crédito formal: saldo, tasa, chip de usura y —para tarjetas— el
/// teaser de la "trampa del pago mínimo" y sus **compras a cuotas**; para
/// préstamos, la cuota y los meses restantes. Tocar abre las acciones.
class CreditTile extends ConsumerWidget {
  final Credit credit;
  final double? usura;
  final VoidCallback onTap;

  const CreditTile({
    super.key,
    required this.credit,
    required this.usura,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final institution = institutionByCode(credit.institutionCode);
    final accent = institution?.color ?? theme.colorScheme.primary;
    final isCard = credit.type == CreditType.creditCard;
    final level = usuraLevelFor(credit.tasaEa, usura);
    // Compras a cuotas activas de esta tarjeta: ocupan cupo (su pendiente) y se
    // listan en su propia sección. Solo aplica a tarjetas.
    final plans = isCard
        ? (ref.watch(installmentPlansForCreditProvider(credit.id)).value ??
                  const <InstallmentPurchase>[])
              .where((p) => !p.isSettled)
              .toList()
        : const <InstallmentPurchase>[];
    final installmentDebt = plans.fold<int>(
      0,
      (sum, p) => sum + remainingBalance(p).pesos,
    );

    return Card(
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
                  CircleAvatar(
                    backgroundColor: accent.withValues(alpha: 0.15),
                    child: Icon(
                      isCard
                          ? Icons.credit_card
                          : Icons.account_balance_outlined,
                      color: accent,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          credit.name,
                          style: theme.textTheme.titleMedium,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Text(
                          '${isCard ? 'Tarjeta' : 'Préstamo'} · ${formatEa(credit.tasaEa)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  _UsuraChip(level: level),
                ],
              ),
              const SizedBox(height: 12),
              // "Deuda", no "Saldo": en una tarjeta "saldo" se confunde con el
              // disponible que muestra la app del banco (hallazgo del 1er
              // tester); currentBalance es lo que se DEBE.
              Text(
                'Deuda',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  Money(credit.currentBalance).format(),
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              if (isCard)
                _CardExtras(credit: credit, installmentDebt: installmentDebt),
              const SizedBox(height: 12),
              if (isCard)
                _CardTrap(credit: credit)
              else
                _LoanInfo(credit: credit),
              if (plans.isNotEmpty) InstallmentPlansSection(plans: plans),
            ],
          ),
        ),
      ),
    );
  }
}

/// Cupo/disponible, **barra de utilización** (semáforo pro-puntaje) y fechas de
/// corte/pago de una tarjeta, cuando se capturaron. El disponible y la
/// utilización se derivan del cupo (no se guardan).
class _CardExtras extends StatelessWidget {
  final Credit credit;

  /// Σ pendiente de las compras a cuotas de la tarjeta: ocupan cupo aunque no
  /// estén en el saldo rotativo. Se descuenta del disponible y suma a la
  /// utilización (N36/N37 Etapa 3).
  final int installmentDebt;
  const _CardExtras({required this.credit, this.installmentDebt = 0});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final children = <Widget>[];

    if (credit.creditLimit != null) {
      final available = availableCupo(
        credit,
        installmentDebt: installmentDebt,
      )!;
      children.add(
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            'Cupo ${Money(credit.creditLimit!).format()} · Disponible '
            '${Money(available).format()}',
            style: muted,
          ),
        ),
      );
    }

    final util = cupoUtilization(credit, installmentDebt: installmentDebt);
    if (util != null) {
      final level = cupoLevelFor(util);
      final color = level.colorFor(theme.brightness);
      final pct = (util * 100).round();
      children.add(const SizedBox(height: 8));
      children.add(
        Semantics(
          excludeSemantics: true,
          label:
              'Utilización del cupo: $pct por ciento, ${level.label}. ${level.hint}',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    'Utilización del cupo',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '$pct% · ${level.label}',
                    style: theme.textTheme.labelMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(5),
                child: LinearProgressIndicator(
                  value: util.clamp(0.0, 1.0),
                  minHeight: 6,
                  color: color,
                  backgroundColor: theme.colorScheme.surfaceContainerHighest,
                ),
              ),
              if (level.hint.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(level.hint, style: muted),
              ],
            ],
          ),
        ),
      );
    }

    final cut = credit.cutDay;
    final due = credit.paymentDueDay;
    String? dateLine;
    if (cut != null && due != null) {
      dateLine =
          'Corta el día $cut · paga antes del día $due '
          '(paga el total para no pagar intereses).';
    } else if (due != null) {
      dateLine = 'Pago el día $due de cada mes.';
    } else if (cut != null) {
      dateLine = 'Corta el día $cut.';
    }
    if (dateLine != null) {
      children.add(const SizedBox(height: 6));
      children.add(Text(dateLine, style: muted));
    }

    final fee = credit.cuotaManejo ?? 0;
    if (fee > 0) {
      children.add(const SizedBox(height: 6));
      children.add(
        Text(
          'Cuota de manejo ${Money(fee).format()}/mes — te cuesta solo por tenerla.',
          style: muted,
        ),
      );
    }

    if (children.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    );
  }
}

class _UsuraChip extends StatelessWidget {
  final UsuraLevel level;
  const _UsuraChip({required this.level});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = level.colorFor(theme.brightness);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(level.icon, size: 16, color: color),
        const SizedBox(width: 4),
        Text(
          level.label,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurface,
          ),
        ),
      ],
    );
  }
}

/// Para préstamos: cuota mensual y meses restantes estimados.
class _LoanInfo extends StatelessWidget {
  final Credit credit;
  const _LoanInfo({required this.credit});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cuota = creditMonthlyPayment(credit);
    final restantes = monthsToPayoffFixed(
      balance: Money(credit.currentBalance),
      annualEffectiveRate: credit.tasaEa,
      payment: cuota,
    );
    final restoText = restantes == null ? '' : ' · faltan ~$restantes meses';
    return Text(
      'Cuota ${cuota.format()}/mes$restoText',
      style: theme.textTheme.bodyMedium,
    );
  }
}

/// Para tarjetas: la trampa del pago mínimo, en una frase de impacto.
class _CardTrap extends StatelessWidget {
  final Credit credit;
  const _CardTrap({required this.credit});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final outcome = cardMinimumPayoff(credit);
    if (outcome == null) {
      // Sin regla de mínimo, el plan/DTI tratan la tarjeta como "solo interés"
      // (no como gratis); reflejarlo aquí para no contradecir esas vistas (N25).
      return Text(
        'Mínimo no configurado: el plan asume solo el interés.',
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      );
    }
    final min = creditMonthlyPayment(credit);
    final danger = theme.brightness == Brightness.dark
        ? const Color(0xFFEF9A9A)
        : const Color(0xFFC62828);

    if (outcome.neverPaysOff) {
      return Row(
        children: [
          Icon(Icons.report_problem_outlined, size: 18, color: danger),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              'Pagando solo el mínimo (${min.format()}), esta deuda no se acaba: '
              'el interés crece más rápido que el abono.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurface,
              ),
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Pago mínimo: ${min.format()}', style: theme.textTheme.bodyMedium),
        const SizedBox(height: 4),
        Text(
          'Pagando solo el mínimo: ${outcome.months} meses y '
          '${outcome.totalInterest.format()} en intereses.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
