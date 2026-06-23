import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';
import 'package:guaca/features/budgets/domain/budget_status.dart';
import 'package:guaca/features/budgets/presentation/budget_providers.dart';
import 'package:guaca/features/dashboard/presentation/dashboard_providers.dart';
import 'package:guaca/features/dashboard/presentation/dashboard_screen.dart';
import 'package:guaca/features/recurring/presentation/recurring_providers.dart';
import 'package:guaca/features/transactions/data/transaction_view.dart';
import 'package:guaca/features/transactions/presentation/transaction_providers.dart';

/// Da un viewport alto para que el `ListView` perezoso construya todas las
/// tarjetas del Inicio (si no, las de más abajo, como "Movimientos recientes",
/// quedan sin construir en el alto por defecto de 600px del test).
void _useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2600);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

/// Construye una cuenta de prueba con los campos mínimos.
Account _account(int id, String name, AccountType type, int balance) => Account(
      id: id,
      name: name,
      type: type,
      institutionCode: null,
      balance: balance,
      archived: false,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

/// Construye una vista de movimiento de prueba (sin categoría).
TransactionView _view(
  int id,
  TransactionType type,
  int amount,
  Account account, {
  String? note,
}) =>
    TransactionView(
      transaction: Transaction(
        id: id,
        type: type,
        amount: amount,
        accountId: account.id,
        categoryId: null,
        date: DateTime(2026, 6, 10),
        note: note,
        createdAt: DateTime(2026, 6, 10),
        updatedAt: DateTime(2026, 6, 10),
      ),
      category: null,
      account: account,
    );

void main() {
  testWidgets('El Dashboard con datos muestra héroe, flujo, cuentas y recientes',
      (tester) async {
    final efectivo = _account(1, 'Efectivo', AccountType.efectivo, 500000);
    final nequi = _account(2, 'Nequi', AccountType.billetera, 120000);

    final views = [
      _view(1, TransactionType.income, 200000, efectivo, note: 'Sueldo'),
      _view(2, TransactionType.expense, 30000, efectivo, note: 'Almuerzo'),
      _view(3, TransactionType.expense, 15000, nequi, note: 'Bus'),
    ];

    _useTallSurface(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountsProvider
              .overrideWith((ref) => Stream.value([efectivo, nequi])),
          monthTransactionsProvider
              .overrideWith((ref, month) => Stream.value(views)),
          recentTransactionsProvider.overrideWith((ref) => Stream.value(views)),
          budgetStatusesProvider.overrideWith(
              (ref, month) => AsyncValue.data(const <BudgetStatus>[])),
          activeRecurringRulesProvider
              .overrideWith((ref) => Stream.value(const <RecurringRule>[])),
        ],
        child: const MaterialApp(home: DashboardScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // Número héroe = saldo total (500.000 + 120.000 = 620.000).
    expect(find.text('Tu dinero'), findsOneWidget);
    expect(find.text(r'$620.000'), findsOneWidget);

    // Flujo del mes con signos explícitos: ingresos +200.000, gastos −45.000.
    expect(find.text('Ingresos'), findsOneWidget);
    expect(find.textContaining('45.000'), findsOneWidget); // gastos (30k + 15k)
    // La línea de apoyo del héroe muestra el neto del mes con signo +.
    expect(find.textContaining('Este mes: +'), findsOneWidget);

    // Resumen de cuentas: ambas cuentas y el acceso "Ver todas".
    expect(find.text('Efectivo'), findsWidgets);
    expect(find.text('Nequi'), findsWidgets);
    expect(find.text('Ver todas'), findsOneWidget);

    // Movimientos recientes: el feed reutiliza TransactionRow (muestra notas).
    expect(find.text('Movimientos recientes'), findsOneWidget);
    expect(find.text('Ver todos'), findsOneWidget);
    expect(find.text('Sin categoría'), findsWidgets);
  });

  testWidgets('El Dashboard vacío invita a empezar', (tester) async {
    _useTallSurface(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountsProvider
              .overrideWith((ref) => Stream.value(const <Account>[])),
          monthTransactionsProvider.overrideWith(
              (ref, month) => Stream.value(const <TransactionView>[])),
          recentTransactionsProvider
              .overrideWith((ref) => Stream.value(const <TransactionView>[])),
          budgetStatusesProvider.overrideWith(
              (ref, month) => AsyncValue.data(const <BudgetStatus>[])),
          activeRecurringRulesProvider
              .overrideWith((ref) => Stream.value(const <RecurringRule>[])),
        ],
        child: const MaterialApp(home: DashboardScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(r'$0'), findsWidgets);
    expect(find.text('Sin movimientos aún este mes'), findsOneWidget);
    expect(find.text('Agregar cuenta'), findsOneWidget);
  });
}
