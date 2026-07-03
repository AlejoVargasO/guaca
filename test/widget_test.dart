import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/notifications/notification_providers.dart';
import 'package:guaca/core/notifications/notification_service.dart';
import 'package:guaca/core/security/app_lock.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';
import 'package:guaca/features/budgets/domain/budget_status.dart';
import 'package:guaca/features/budgets/presentation/budget_providers.dart';
import 'package:guaca/features/dashboard/presentation/dashboard_providers.dart';
import 'package:guaca/features/debts/data/informal_debt_view.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:guaca/features/transactions/data/transaction_view.dart';
import 'package:guaca/features/transactions/presentation/transaction_providers.dart';
import 'package:guaca/main.dart';

/// Notificaciones de mentira: en el entorno de test no existe el plugin nativo.
class _NoopNotifications extends NotificationService {
  @override
  Future<void> init() async {}
  @override
  Future<void> requestPermission() async {}
  @override
  Future<void> show({
    required int id,
    required String title,
    required String body,
  }) async {}
}

void main() {
  testWidgets('La app arranca en Inicio con las tres pestañas',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          notificationServiceProvider.overrideWith((ref) => _NoopNotifications()),
          // El gate de bloqueo lee su ajuste de la BD; sin tocar la BD real.
          appLockEnabledProvider.overrideWith((ref) => Stream.value(false)),
          // Sin tocar la base de datos real: todo vacío.
          accountsProvider
              .overrideWith((ref) => Stream.value(const <Account>[])),
          // El family por mes cubre Movimientos y el mes en curso del Dashboard.
          monthTransactionsProvider.overrideWith(
              (ref, month) => Stream.value(const <TransactionView>[])),
          recentTransactionsProvider
              .overrideWith((ref) => Stream.value(const <TransactionView>[])),
          // El Dashboard lee el resumen de presupuestos; sin tocar la BD real.
          budgetStatusesProvider.overrideWith(
              (ref, month) => AsyncValue.data(const <BudgetStatus>[])),
          // La pestaña Deudas está montada (IndexedStack); sin tocar la BD real.
          creditsProvider.overrideWith((ref) => Stream.value(const <Credit>[])),
          informalDebtsProvider.overrideWith(
              (ref) => const AsyncValue.data(<InformalDebtView>[])),
          usuraConsumoProvider.overrideWith((ref) => Stream.value(null)),
        ],
        child: const GuacaApp(),
      ),
    );
    await tester.pumpAndSettle();

    // El número héroe del Dashboard y las etiquetas de navegación.
    expect(find.text('Tu dinero'), findsOneWidget);
    expect(find.text('Inicio'), findsWidgets);
    expect(find.text('Movimientos'), findsWidgets);
    expect(find.text('Cuentas'), findsWidgets);
  });
}
