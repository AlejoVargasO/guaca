import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/database_provider.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/notifications/notification_providers.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';
import 'package:guaca/features/budgets/presentation/budget_providers.dart';
import 'package:guaca/features/dashboard/presentation/dashboard_providers.dart';
import 'package:guaca/features/debts/data/card_fee_service.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:guaca/features/reports/domain/bucket_breakdown.dart';
import 'package:guaca/features/reports/presentation/reports_providers.dart';
import 'package:guaca/features/recurring/data/payment_reminder_service.dart';
import 'package:guaca/features/recurring/data/recurring_engine_service.dart';
import 'package:guaca/features/recurring/data/recurring_rule_repository.dart';
import 'package:guaca/features/recurring/domain/recurrence_schedule.dart';
import 'package:guaca/features/transactions/presentation/transaction_providers.dart';

/// Repositorio de reglas de recurrencia (singleton, como los demás repos).
final recurringRuleRepositoryProvider = Provider<RecurringRuleRepository>((
  ref,
) {
  return RecurringRuleRepository(ref.watch(databaseProvider));
});

/// Motor que auto-registra (y materializa "de un toque") las reglas vencidas.
/// El gancho `onExpenseCreated` conecta cada gasto materializado con el aviso
/// de presupuesto/gustos (antes solo los gastos manuales avisaban y las
/// suscripciones en piloto automático cruzaban el tope en silencio — review
/// Slice 5). Accesorio: cualquier fallo del aviso se traga (el movimiento ya
/// quedó commiteado), igual que en el sheet de captura.
final recurringEngineServiceProvider = Provider<RecurringEngineService>((ref) {
  return RecurringEngineService(
    ref.watch(recurringRuleRepositoryProvider),
    ref.watch(transactionRepositoryProvider),
    ref.watch(databaseProvider),
    onExpenseCreated: (categoryId, date) async {
      try {
        await ref
            .read(budgetAlertServiceProvider)
            .onExpenseRecorded(
              categoryId: categoryId,
              date: date,
              monthlyIncome: ref.read(monthlyIncomeProvider).amount,
              preset:
                  ref.read(bucketPresetProvider).value ??
                  BucketPreset.fiftyThirtyTwenty,
            );
      } catch (_) {
        // El aviso es secundario; el gasto ya está commiteado.
      }
    },
  );
});

/// Servicio que cobra la cuota de manejo mensual de las tarjetas (Oleada 2).
/// El gancho de avisos se cablea igual que en el motor de recurrencias: la
/// cuota es un gasto 100% automático y sin él cruzaba el tope del presupuesto
/// en silencio (auditoría final M11).
final cardFeeServiceProvider = Provider<CardFeeService>((ref) {
  return CardFeeService(
    ref.watch(creditRepositoryProvider),
    ref.watch(transactionRepositoryProvider),
    ref.watch(databaseProvider),
    onExpenseCreated: (categoryId, date) async {
      try {
        await ref
            .read(budgetAlertServiceProvider)
            .onExpenseRecorded(
              categoryId: categoryId,
              date: date,
              monthlyIncome: ref.read(monthlyIncomeProvider).amount,
              preset:
                  ref.read(bucketPresetProvider).value ??
                  BucketPreset.fiftyThirtyTwenty,
            );
      } catch (_) {
        // El aviso es secundario; el cargo ya está commiteado.
      }
    },
  );
});

/// Servicio que agenda los recordatorios por fecha (tarjetas + recurrencias).
final paymentReminderServiceProvider = Provider<PaymentReminderService>((ref) {
  return PaymentReminderService(
    ref.watch(creditRepositoryProvider),
    ref.watch(recurringRuleRepositoryProvider),
    ref.watch(notificationServiceProvider),
  );
});

/// Hoy a medianoche local. Igual idea que `currentMonthProvider`: se cachea al
/// leerse y el Dashboard lo invalida al volver a primer plano (cruce de día).
final todayProvider = Provider<DateTime>((ref) {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day);
});

/// Todas las reglas (activas e inactivas) para la pantalla de gestión. Reactivo.
final allRecurringRulesProvider = StreamProvider<List<RecurringRule>>((ref) {
  return ref.watch(recurringRuleRepositoryProvider).watchAllRules();
});

/// Solo las reglas activas, próximas primero. Alimenta el resumen del Dashboard.
final activeRecurringRulesProvider = StreamProvider<List<RecurringRule>>((ref) {
  return ref.watch(recurringRuleRepositoryProvider).watchActiveRules();
});

/// Reglas activas ya vencidas hoy (insumo de la confirmación "un toque").
final dueRulesTodayProvider = FutureProvider.autoDispose<List<RecurringRule>>((
  ref,
) {
  final today = ref.watch(todayProvider);
  return ref.watch(recurringRuleRepositoryProvider).dueAsOf(today);
});

/// Resumen de pagos fijos para la tarjeta del Inicio: cuántas reglas hay, cuánto
/// de gasto queda pendiente este mes, y la **previsión calmada** (lo que te queda
/// tras esos fijos). Pendiente = cada ocurrencia de gasto que vence este mes
/// (incluidas las semanal/quincenal, que caen varias veces) o que ya venció y
/// sigue sin pagarse.
class RecurringHighlight {
  final int totalActive;
  final int pendingCount;
  final Money pendingExpense;
  final Money forecast;

  const RecurringHighlight({
    required this.totalActive,
    required this.pendingCount,
    required this.pendingExpense,
    required this.forecast,
  });
}

final recurringHighlightProvider = Provider<RecurringHighlight>((ref) {
  final rules =
      ref.watch(activeRecurringRulesProvider).value ?? const <RecurringRule>[];
  final month = ref.watch(currentMonthProvider);
  final balance = ref.watch(totalBalanceProvider);

  final firstOfNextMonth = DateTime(month.year, month.month + 1, 1);
  var pendingCount = 0;
  var pendingExpense = 0;
  for (final r in rules) {
    if (r.type != TransactionType.expense) continue;
    final end = r.endDate;
    // Cuenta TODAS las ocurrencias que vencen en/antes del fin del mes en curso
    // (incluye atrasadas sin pagar y las varias de una regla semanal/quincenal),
    // no solo la próxima.
    var occ = DateTime(
      r.nextDueDate.year,
      r.nextDueDate.month,
      r.nextDueDate.day,
    );
    var guard = 0;
    while (occ.isBefore(firstOfNextMonth) && guard < 60) {
      if (end != null && occ.isAfter(DateTime(end.year, end.month, end.day))) {
        break;
      }
      pendingCount++;
      pendingExpense += r.amount;
      occ = computeNextDueDate(
        frequency: r.frequency,
        dayOfMonth: r.dayOfMonth,
        from: occ,
      );
      guard++;
    }
  }
  return RecurringHighlight(
    totalActive: rules.length,
    pendingCount: pendingCount,
    pendingExpense: Money(pendingExpense),
    forecast: Money(balance.pesos - pendingExpense),
  );
});
