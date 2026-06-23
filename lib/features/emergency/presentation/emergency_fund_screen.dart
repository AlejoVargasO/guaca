import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/theme/app_colors.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart'
    show settingsRepositoryProvider;
import 'package:guaca/features/emergency/presentation/emergency_providers.dart';

/// Pantalla del fondo de emergencia: explica el cálculo, muestra el progreso y
/// deja configurar los meses de cobertura y la cuenta de ahorro ligada.
class EmergencyFundScreen extends ConsumerWidget {
  const EmergencyFundScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const EmergencyFundScreen()),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final fund = ref.watch(emergencyFundProvider);
    final months = fund.months;
    final accounts = ref.watch(accountsProvider).value ?? const <Account>[];
    final savings =
        accounts.where((a) => a.type == AccountType.ahorro).toList();
    final linkedId = ref.watch(emergencyAccountIdProvider).value;
    // Sanea el id: si la cuenta ligada ya no es una de ahorro activa, cae a null
    // ("todas"), para no romper el DropdownButton (patrón _resolveAccountId).
    final selectedId =
        savings.any((a) => a.id == linkedId) ? linkedId : null;
    final good = AppColors.incomeFor(theme.brightness);

    return Scaffold(
      appBar: AppBar(title: const Text('Fondo de emergencia')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Tu meta', style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  if (!fund.hasNeedData)
                    Text(
                      'Aún no tenemos suficientes gastos de "necesidad" para '
                      'calcular tu meta. Clasifica tus gastos esenciales (arriendo, '
                      'servicios, mercado, salud) con el cubo "Necesidades" y vuelve.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    )
                  else ...[
                    Text(
                      Money(fund.target).format(),
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Text(
                      '$months meses × ${Money(fund.monthlyNeed).format()} de '
                      'gastos esenciales al mes',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 16),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: fund.progress,
                        minHeight: 10,
                        color:
                            fund.achieved ? good : theme.colorScheme.primary,
                        backgroundColor:
                            theme.colorScheme.surfaceContainerHighest,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Llevas ${Money(fund.currentSaved).format()}',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 4),
                    if (fund.achieved)
                      Row(
                        children: [
                          Icon(Icons.check_circle_outline, size: 18, color: good),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '¡Listo! Tienes $months meses de gastos esenciales '
                              'cubiertos.',
                              style: theme.textTheme.bodyMedium,
                            ),
                          ),
                        ],
                      )
                    else
                      Text(
                        'Te faltan ${Money(fund.remaining).format()}. Si apartas '
                        '~${Money(fund.suggestedMonthly).format()} al mes, lo '
                        'tienes en un año.',
                        style: theme.textTheme.bodyMedium,
                      ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text('Ajustes del fondo', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          Card(
            child: Column(
              children: [
                ListTile(
                  title: const Text('Meses de cobertura'),
                  subtitle: const Text(
                      'Cuántos meses de gastos esenciales quieres tener guardados.'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        tooltip: 'Menos meses',
                        icon: const Icon(Icons.remove_circle_outline),
                        onPressed: months <= 3
                            ? null
                            : () => ref
                                .read(settingsRepositoryProvider)
                                .setEmergencyMonths(months - 1),
                      ),
                      Text('$months', style: theme.textTheme.titleMedium),
                      IconButton(
                        tooltip: 'Más meses',
                        icon: const Icon(Icons.add_circle_outline),
                        onPressed: months >= 12
                            ? null
                            : () => ref
                                .read(settingsRepositoryProvider)
                                .setEmergencyMonths(months + 1),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  title: const Text('Cuenta del fondo'),
                  subtitle: Text(
                    savings.isEmpty
                        ? 'Crea una cuenta de tipo "Ahorro" para ligarla a tu fondo.'
                        : 'De dónde leemos lo ya ahorrado.',
                  ),
                  trailing: savings.isEmpty
                      ? null
                      : ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 170),
                          child: DropdownButton<int?>(
                            value: selectedId,
                            isExpanded: true,
                            onChanged: (v) => ref
                                .read(settingsRepositoryProvider)
                                .setEmergencyAccountId(v),
                            items: [
                              const DropdownMenuItem<int?>(
                                value: null,
                                child: Text('Todas las de ahorro',
                                    maxLines: 1, overflow: TextOverflow.ellipsis),
                              ),
                              for (final a in savings)
                                DropdownMenuItem<int?>(
                                  value: a.id,
                                  child: Text(a.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis),
                                ),
                            ],
                          ),
                        ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Tu fondo de emergencia se calcula solo: el promedio de tus gastos '
            'esenciales (las categorías con cubo "Necesidades") de los últimos '
            'meses, multiplicado por los meses de cobertura. En Colombia se suele '
            'recomendar entre 3 y 6 meses.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}
