import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';
import 'package:guaca/features/budgets/domain/budget_status.dart';
import 'package:guaca/features/budgets/presentation/budget_providers.dart';
import 'package:guaca/features/dashboard/presentation/dashboard_providers.dart';
import 'package:guaca/features/dashboard/presentation/dashboard_screen.dart';
import 'package:guaca/features/dashboard/presentation/widgets/balance_hero.dart';
import 'package:guaca/features/dashboard/presentation/widgets/first_steps_card.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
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
  gmfExempt: false,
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
}) => TransactionView(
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

/// Construye una tarjeta-crédito de prueba con deuda [balance].
Credit _credit(int id, String name, int balance) => Credit(
  id: id,
  type: CreditType.creditCard,
  name: name,
  institutionCode: null,
  currentBalance: balance,
  principalOriginal: null,
  tasaEa: 0.28,
  creditLimit: null,
  cutDay: null,
  paymentDueDay: null,
  minPaymentType: null,
  minPaymentValue: null,
  minPaymentFloor: null,
  modality: null,
  termMonths: null,
  startDate: null,
  isPaid: false,
  settledAt: null,
  createdAt: DateTime(2026, 1, 1),
  updatedAt: DateTime(2026, 1, 1),
);

void main() {
  testWidgets('El Dashboard con datos muestra héroe, flujo, cuentas y recientes', (
    tester,
  ) async {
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
          accountsProvider.overrideWith(
            (ref) => Stream.value([efectivo, nequi]),
          ),
          creditsProvider.overrideWith((ref) => Stream.value(const <Credit>[])),
          // "Tu dinero" espera las TRES fuentes (gate anti-parcial, pulido F2).
          installmentPurchasesProvider.overrideWith(
            (ref) => Stream.value(const <InstallmentPurchase>[]),
          ),
          monthTransactionsProvider.overrideWith(
            (ref, month) => Stream.value(views),
          ),
          recentTransactionsProvider.overrideWith((ref) => Stream.value(views)),
          budgetStatusesProvider.overrideWith(
            (ref, month) => AsyncValue.data(const <BudgetStatus>[]),
          ),
          activeRecurringRulesProvider.overrideWith(
            (ref) => Stream.value(const <RecurringRule>[]),
          ),
          // La tarjeta de onboarding se despide: estos tests miran lo demás.
          firstStepsProvider.overrideWithValue(
            const FirstStepsState(
              ready: true,
              dismissed: true,
              hasAccount: true,
              hasMovement: true,
              hasBudget: true,
            ),
          ),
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
          accountsProvider.overrideWith(
            (ref) => Stream.value(const <Account>[]),
          ),
          creditsProvider.overrideWith((ref) => Stream.value(const <Credit>[])),
          // "Tu dinero" espera las TRES fuentes (gate anti-parcial, pulido F2).
          installmentPurchasesProvider.overrideWith(
            (ref) => Stream.value(const <InstallmentPurchase>[]),
          ),
          monthTransactionsProvider.overrideWith(
            (ref, month) => Stream.value(const <TransactionView>[]),
          ),
          recentTransactionsProvider.overrideWith(
            (ref) => Stream.value(const <TransactionView>[]),
          ),
          budgetStatusesProvider.overrideWith(
            (ref, month) => AsyncValue.data(const <BudgetStatus>[]),
          ),
          activeRecurringRulesProvider.overrideWith(
            (ref) => Stream.value(const <RecurringRule>[]),
          ),
          // La tarjeta de onboarding se despide: estos tests miran lo demás.
          firstStepsProvider.overrideWithValue(
            const FirstStepsState(
              ready: true,
              dismissed: true,
              hasAccount: true,
              hasMovement: true,
              hasBudget: true,
            ),
          ),
        ],
        child: const MaterialApp(home: DashboardScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(r'$0'), findsWidgets);
    expect(find.text('Sin movimientos aún este mes'), findsOneWidget);
    expect(find.text('Agregar cuenta'), findsOneWidget);
  });

  testWidgets(
    'Tu dinero muestra las cuentas y el desglose de deudas con el neto',
    (tester) async {
      final efectivo = _account(1, 'Efectivo', AccountType.efectivo, 500000);
      final visa = _credit(1, 'Visa', 200000); // deuda $200.000

      _useTallSurface(tester);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            accountsProvider.overrideWith((ref) => Stream.value([efectivo])),
            creditsProvider.overrideWith((ref) => Stream.value([visa])),
            installmentPurchasesProvider.overrideWith(
              (ref) => Stream.value(const <InstallmentPurchase>[]),
            ),
            monthTransactionsProvider.overrideWith(
              (ref, month) => Stream.value(const <TransactionView>[]),
            ),
            recentTransactionsProvider.overrideWith(
              (ref) => Stream.value(const <TransactionView>[]),
            ),
            budgetStatusesProvider.overrideWith(
              (ref, month) => AsyncValue.data(const <BudgetStatus>[]),
            ),
            activeRecurringRulesProvider.overrideWith(
              (ref) => Stream.value(const <RecurringRule>[]),
            ),
            // La tarjeta de onboarding se despide: estos tests miran lo demás.
            firstStepsProvider.overrideWithValue(
              const FirstStepsState(
                ready: true,
                dismissed: true,
                hasAccount: true,
                hasMovement: true,
                hasBudget: true,
              ),
            ),
          ],
          child: const MaterialApp(home: DashboardScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // El número grande es lo que hay EN CUENTAS (pedido del 1er tester: el
      // neto negativo como héroe desanimaba); el neto baja al desglose. El monto
      // también sale en el resumen de cuentas → acotar el finder al héroe.
      expect(find.text('Tu dinero'), findsOneWidget);
      expect(
        find.descendant(
          of: find.byType(BalanceHero),
          matching: find.text(r'$500.000'),
        ),
        findsOneWidget,
      );
      expect(find.text('Deudas −\$200.000  ·  Neto \$300.000'), findsOneWidget);
    },
  );

  testWidgets('Con más deuda que plata, el desglose muestra el neto negativo', (
    tester,
  ) async {
    final efectivo = _account(1, 'Efectivo', AccountType.efectivo, 3001710);
    final visa = _credit(1, 'Visa', 5483507);

    _useTallSurface(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          accountsProvider.overrideWith((ref) => Stream.value([efectivo])),
          creditsProvider.overrideWith((ref) => Stream.value([visa])),
          installmentPurchasesProvider.overrideWith(
            (ref) => Stream.value(const <InstallmentPurchase>[]),
          ),
          monthTransactionsProvider.overrideWith(
            (ref, month) => Stream.value(const <TransactionView>[]),
          ),
          recentTransactionsProvider.overrideWith(
            (ref) => Stream.value(const <TransactionView>[]),
          ),
          budgetStatusesProvider.overrideWith(
            (ref, month) => AsyncValue.data(const <BudgetStatus>[]),
          ),
          activeRecurringRulesProvider.overrideWith(
            (ref) => Stream.value(const <RecurringRule>[]),
          ),
          firstStepsProvider.overrideWithValue(
            const FirstStepsState(
              ready: true,
              dismissed: true,
              hasAccount: true,
              hasMovement: true,
              hasBudget: true,
            ),
          ),
        ],
        child: const MaterialApp(home: DashboardScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // El caso real del tester: cuentas $3.001.710, deudas $5.483.507. El héroe
    // ya no es un "−$2.481.797" gigante: cuentas arriba, neto en el desglose.
    expect(
      find.descendant(
        of: find.byType(BalanceHero),
        matching: find.text(r'$3.001.710'),
      ),
      findsOneWidget,
    );
    expect(
      find.text('Deudas −\$5.483.507  ·  Neto −\$2.481.797'),
      findsOneWidget,
    );
  });
}
