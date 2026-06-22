import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/budgets/data/budget_view.dart';
import 'package:guaca/features/budgets/domain/budget_status.dart';
import 'package:guaca/features/budgets/presentation/budget_providers.dart';
import 'package:guaca/features/budgets/presentation/budget_screen.dart';

BudgetStatus _status(int id, String name, int limit, int spent) => BudgetStatus(
      categoryId: id,
      categoryName: name,
      categoryIcon: 'otros',
      categoryColor: 0xFF000000,
      categoryArchived: false,
      limit: Money(limit),
      spent: Money(spent),
    );

void main() {
  testWidgets('Presupuesto con datos muestra encabezado, filas y semáforo',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          budgetStatusesProvider.overrideWith(
            (ref, month) => AsyncValue.data([
              _status(1, 'Mercado', 400000, 380000), // 95% → danger
              _status(2, 'Transporte', 100000, 30000), // 30% → ok
            ]),
          ),
          monthBudgetsProvider
              .overrideWith((ref, month) => Stream.value(const <BudgetView>[])),
        ],
        child: const MaterialApp(home: BudgetScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Presupuestado'), findsOneWidget);
    expect(find.text('Mercado'), findsOneWidget);
    expect(find.text('Transporte'), findsOneWidget);
    expect(find.text('Casi al tope'), findsWidgets); // semáforo en texto
    expect(find.text('Vas bien'), findsWidgets);
  });

  testWidgets('Presupuesto vacío invita a empezar', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          budgetStatusesProvider.overrideWith(
            (ref, month) => AsyncValue.data(const <BudgetStatus>[]),
          ),
          // Mes anterior sin presupuestos → el botón "Copiar" se oculta.
          monthBudgetsProvider
              .overrideWith((ref, month) => Stream.value(const <BudgetView>[])),
        ],
        child: const MaterialApp(home: BudgetScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Aún no tienes presupuestos'), findsOneWidget);
    // Sin nada que copiar, el botón no aparece (no promete algo que no cumple).
    expect(find.text('Copiar límites del mes pasado'), findsNothing);
  });
}
