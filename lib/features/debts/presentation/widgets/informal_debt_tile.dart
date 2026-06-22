import 'package:flutter/material.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/informal_debts_table.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/theme/app_colors.dart';
import 'package:guaca/features/debts/data/informal_debt_view.dart';
import 'package:guaca/features/debts/domain/usura_status.dart';
import 'package:guaca/features/debts/presentation/debt_format.dart';

/// Tarjeta de una deuda informal: dirección (te debe / le debes), persona,
/// saldo, y —si es gota a gota— la tasa convertida a E.A. con su alerta de usura
/// (concientización del costo real). Tocar abre las acciones (abono / aumentar).
class InformalDebtTile extends StatelessWidget {
  final InformalDebtView view;
  final double? usura;
  final VoidCallback onTap;

  const InformalDebtTile({
    super.key,
    required this.view,
    required this.usura,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final debt = view.debt;
    final theyOweMe = debt.type == InformalDebtType.theyOweMe;
    final dirColor =
        theyOweMe ? AppColors.income : theme.colorScheme.onSurface;
    final ea = informalEa(debt);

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
                    backgroundColor: dirColor.withValues(alpha: 0.15),
                    child: Icon(
                      theyOweMe
                          ? Icons.call_received
                          : Icons.call_made,
                      color: dirColor,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(debt.personName,
                            style: theme.textTheme.titleMedium,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis),
                        Text(
                          theyOweMe ? 'Te debe' : 'Le debes',
                          style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant),
                        ),
                      ],
                    ),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      Money(view.balance).format(),
                      style: theme.textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              if (ea != null) ...[
                const SizedBox(height: 12),
                _GotaGota(debt: debt, ea: ea, usura: usura),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Aviso del costo real de la deuda con interés: la tasa pactada, su equivalente
/// E.A., y la comparación REAL contra la usura (no asumimos que siempre la
/// supera: 2% mensual ≈ 26,8% E.A. está por debajo del techo).
class _GotaGota extends StatelessWidget {
  final InformalDebt debt;
  final double ea;
  final double? usura;

  const _GotaGota({required this.debt, required this.ea, required this.usura});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final level = usuraLevelFor(ea, usura);
    final color = level.colorFor(theme.brightness);
    final rate = debt.interestRate ?? 0;
    final freqLabel = switch (debt.interestFrequency) {
      InterestFrequency.daily => 'diario',
      InterestFrequency.weekly => 'semanal',
      InterestFrequency.biweekly => 'quincenal',
      InterestFrequency.monthly || null => 'mensual',
    };
    final ratePct = (rate * 100).toStringAsFixed(0);
    final suffix = switch (level) {
      UsuraLevel.over => ' Costo altísimo: supera la tasa de usura.',
      UsuraLevel.near => ' Ojo: se acerca a la tasa de usura.',
      UsuraLevel.ok => '',
    };

    return Row(
      children: [
        Icon(level.icon, size: 18, color: color),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            '$ratePct% $freqLabel ≈ ${formatEa(ea)}.$suffix',
            style: theme.textTheme.bodySmall
                ?.copyWith(color: theme.colorScheme.onSurface),
          ),
        ),
      ],
    );
  }
}
