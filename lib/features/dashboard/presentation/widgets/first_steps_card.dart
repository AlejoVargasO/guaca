import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/navigation/home_tab.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';
import 'package:guaca/features/accounts/presentation/widgets/account_form_sheet.dart';
import 'package:guaca/features/budgets/presentation/budget_providers.dart';
import 'package:guaca/features/dashboard/presentation/dashboard_providers.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:guaca/features/transactions/data/transaction_view.dart';
import 'package:guaca/features/transactions/presentation/widgets/transaction_entry_sheet.dart';

/// Estado de la tarjeta "Primeros pasos" del Inicio: onboarding **guiado con
/// datos REALES** (nada se borra al terminar — lo que el usuario crea ES su
/// configuración). Cada check se deriva de los datos vivos: no hay tablas
/// nuevas, sobrevive a cerrar la app a mitad, y quien restaura un respaldo
/// nunca la ve (sus pasos ya están hechos).
class FirstStepsState {
  /// ¿Las tres fuentes ya cargaron? (anti-flash: no mostrar la tarjeta con
  /// checks a medias mientras los streams resuelven en frío).
  final bool ready;

  /// El usuario la completó o la descartó: no volver a mostrarla NUNCA
  /// (aunque después borre sus datos — sería un regaño, no una guía).
  final bool dismissed;

  final bool hasAccount;
  final bool hasMovement;
  final bool hasBudget;

  const FirstStepsState({
    required this.ready,
    required this.dismissed,
    required this.hasAccount,
    required this.hasMovement,
    required this.hasBudget,
  });

  bool get allDone => hasAccount && hasMovement && hasBudget;

  /// ¿La tarjeta debe estar en pantalla?
  bool get show => ready && !dismissed && !allDone;
}

/// ¿Se descartó/completó "Primeros pasos"? Persistido en UserSettings.
final firstStepsDismissedProvider = StreamProvider<bool>((ref) {
  return ref.watch(settingsRepositoryProvider).watchFirstStepsDismissed();
});

/// ¿Hay al menos un presupuesto (de cualquier mes)? Reactivo.
final hasAnyBudgetProvider = StreamProvider<bool>((ref) {
  return ref.watch(budgetRepositoryProvider).watchHasAnyBudget();
});

/// Deriva los checks de los streams que el Inicio ya observa (cuentas y
/// movimientos recientes) + el de presupuestos: cero queries nuevas de peso.
final firstStepsProvider = Provider<FirstStepsState>((ref) {
  final dismissed = ref.watch(firstStepsDismissedProvider);
  final accounts = ref.watch(allAccountsProvider);
  final recent = ref.watch(recentTransactionsProvider);
  final budgets = ref.watch(hasAnyBudgetProvider);
  return FirstStepsState(
    ready:
        dismissed.hasValue &&
        accounts.hasValue &&
        recent.hasValue &&
        budgets.hasValue,
    dismissed: dismissed.value ?? false,
    hasAccount: (accounts.value ?? const <Account>[]).isNotEmpty,
    hasMovement: (recent.value ?? const <TransactionView>[]).isNotEmpty,
    hasBudget: budgets.value ?? false,
  );
});

/// Tarjeta "Primeros pasos": checklist de 3 acciones reales que dejan a Guaca
/// andando. Cada fila abre el formulario REAL correspondiente; los checks se
/// marcan solos al existir el dato. Al completar los tres, celebra con un
/// SnackBar y se despide para siempre. "Omitir" también la despide (persistido).
class FirstStepsCard extends ConsumerWidget {
  const FirstStepsCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final state = ref.watch(firstStepsProvider);

    // Al marcar el ÚLTIMO paso: celebrar una vez y no volver a aparecer.
    ref.listen<FirstStepsState>(firstStepsProvider, (prev, next) {
      if (prev != null &&
          prev.ready &&
          !prev.allDone &&
          next.allDone &&
          !next.dismissed) {
        ref.read(settingsRepositoryProvider).setFirstStepsDismissed(true);
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(
            content: Text('¡Listo! Guaca ya está andando con tus datos.'),
          ),
        );
      }
    });

    if (!state.show) return const SizedBox.shrink();

    // El margen va DENTRO (no un SizedBox del padre): oculta, la tarjeta no
    // deja un hueco doble en la lista del Inicio.
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        margin: EdgeInsets.zero,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Primeros pasos', style: theme.textTheme.titleMedium),
                  TextButton(
                    onPressed: () => ref
                        .read(settingsRepositoryProvider)
                        .setFirstStepsDismissed(true),
                    child: const Text('Omitir'),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Text(
                  'Tres toques y Guaca queda andando con tus datos de verdad.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              _StepRow(
                done: state.hasAccount,
                title: 'Crea tu primera cuenta',
                subtitle: 'Efectivo, banco o billetera.',
                onTap: () => AccountFormSheet.show(context),
              ),
              _StepRow(
                done: state.hasMovement,
                title: 'Anota tu primer movimiento',
                subtitle: 'Un gasto o un ingreso de estos días.',
                onTap: () => TransactionEntrySheet.show(context),
              ),
              _StepRow(
                done: state.hasBudget,
                title: 'Ponle tope a una categoría',
                subtitle: 'Tu primer presupuesto con semáforo.',
                onTap: () => ref
                    .read(homeTabProvider.notifier)
                    .select(HomeTab.presupuesto),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StepRow extends StatelessWidget {
  final bool done;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  const _StepRow({
    required this.done,
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 4),
      dense: true,
      leading: Icon(
        done ? Icons.check_circle : Icons.radio_button_unchecked,
        color: done
            ? theme.colorScheme.primary
            : theme.colorScheme.onSurfaceVariant,
      ),
      title: Text(
        title,
        style: done
            ? theme.textTheme.bodyLarge?.copyWith(
                decoration: TextDecoration.lineThrough,
                color: theme.colorScheme.onSurfaceVariant,
              )
            : theme.textTheme.bodyLarge,
      ),
      subtitle: done ? null : Text(subtitle),
      trailing: done ? null : const Icon(Icons.chevron_right),
      // Un paso hecho no re-abre nada (calma: la tarjeta es una guía, no
      // un menú); los pendientes sí llevan a su formulario real.
      onTap: done ? null : onTap,
    );
  }
}
