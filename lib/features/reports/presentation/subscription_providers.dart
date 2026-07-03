import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:guaca/features/reports/domain/subscription_detector.dart';
import 'package:guaca/features/transactions/data/transaction_view.dart';
import 'package:guaca/features/transactions/presentation/transaction_providers.dart';

/// Ventana de detección de posibles suscripciones: los últimos 6 meses
/// (suficiente para ver ≥3 cobros mensuales y tolerar un mes saltado).
const subscriptionWindowMonths = 6;

/// Claves de posibles suscripciones que el usuario descartó ("ya la revisé").
final dismissedSubscriptionsProvider = StreamProvider<Set<String>>((ref) {
  return ref.watch(settingsRepositoryProvider).watchDismissedSubscriptions();
});

/// Posibles suscripciones detectadas en la ventana multi-mes, sin las
/// descartadas. Mismo patrón de fan-out por mes que `monthlyFlowProvider`:
/// reusa la suscripción cacheada de `monthTransactionsProvider` por (año, mes)
/// — cero queries nuevas —; un mes que aún carga aporta 0 movimientos y el
/// resultado se re-emite cuando termina. Reactivo y descartable.
final subscriptionSuspectsProvider =
    Provider.autoDispose<List<SubscriptionSuspect>>((ref) {
  final now = DateTime.now();
  final anchor = DateTime(now.year, now.month);
  final views = <TransactionView>[
    for (var i = subscriptionWindowMonths - 1; i >= 0; i--)
      ...ref
              .watch(monthTransactionsProvider(
                  DateTime(anchor.year, anchor.month - i)))
              .value ??
          const <TransactionView>[],
  ];
  // Hasta no saber QUÉ está descartado, no se muestra nada: si no, al abrir
  // Reportes las descartadas parpadearían un instante y volverían a
  // esconderse (review).
  final dismissedAsync = ref.watch(dismissedSubscriptionsProvider);
  if (!dismissedAsync.hasValue) return const [];
  final dismissed = dismissedAsync.value ?? const <String>{};
  return [
    for (final s in detectSubscriptions(views, now: now))
      if (!dismissed.contains(s.key)) s,
  ];
});
