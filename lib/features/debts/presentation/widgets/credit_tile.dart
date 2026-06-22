import 'package:flutter/material.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/accounts/domain/institution.dart';
import 'package:guaca/features/debts/domain/payoff_time.dart';
import 'package:guaca/features/debts/domain/usura_status.dart';
import 'package:guaca/features/debts/presentation/debt_format.dart';

/// Tarjeta de un crédito formal: saldo, tasa, chip de usura y —para tarjetas— el
/// teaser de la "trampa del pago mínimo"; para préstamos, la cuota y los meses
/// restantes. Tocar abre las acciones (abono / eliminar).
class CreditTile extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final institution = institutionByCode(credit.institutionCode);
    final accent = institution?.color ?? theme.colorScheme.primary;
    final isCard = credit.type == CreditType.creditCard;
    final level = usuraLevelFor(credit.tasaEa, usura);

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
                        Text(credit.name,
                            style: theme.textTheme.titleMedium,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                        Text(
                          '${isCard ? 'Tarjeta' : 'Préstamo'} · ${formatEa(credit.tasaEa)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  _UsuraChip(level: level),
                ],
              ),
              const SizedBox(height: 12),
              Text('Saldo',
                  style: theme.textTheme.labelMedium
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  Money(credit.currentBalance).format(),
                  style: theme.textTheme.headlineSmall
                      ?.copyWith(fontWeight: FontWeight.bold),
                ),
              ),
              if (isCard) _CardExtras(credit: credit),
              const SizedBox(height: 12),
              if (isCard) _CardTrap(credit: credit) else _LoanInfo(credit: credit),
            ],
          ),
        ),
      ),
    );
  }
}

/// Cupo/disponible y fechas de una tarjeta, cuando se capturaron. El disponible
/// se deriva (cupo − saldo).
class _CardExtras extends StatelessWidget {
  final Credit credit;
  const _CardExtras({required this.credit});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final lines = <String>[];
    if (credit.creditLimit != null) {
      final available = credit.creditLimit! - credit.currentBalance;
      lines.add(
          'Cupo ${Money(credit.creditLimit!).format()} · Disponible ${Money(available).format()}');
    }
    final cut = credit.cutDay;
    final due = credit.paymentDueDay;
    if (cut != null && due != null) {
      lines.add('Corte día $cut · Pago día $due');
    } else if (due != null) {
      lines.add('Pago día $due');
    } else if (cut != null) {
      lines.add('Corte día $cut');
    }
    if (lines.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Text(lines.join('\n'), style: style),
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
        Text(level.label,
            style: theme.textTheme.labelSmall
                ?.copyWith(color: theme.colorScheme.onSurface)),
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
    final restoText =
        restantes == null ? '' : ' · faltan ~$restantes meses';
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
      return Text('Mínimo no configurado: el plan asume solo el interés.',
          style: theme.textTheme.bodyMedium
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant));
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
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurface),
            ),
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Pago mínimo: ${min.format()}',
            style: theme.textTheme.bodyMedium),
        const SizedBox(height: 4),
        Text(
          'Pagando solo el mínimo: ${outcome.months} meses y '
          '${outcome.totalInterest.format()} en intereses.',
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ],
    );
  }
}
