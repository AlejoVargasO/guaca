import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';
import 'package:guaca/features/categories/presentation/category_providers.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:guaca/features/reports/presentation/reports_providers.dart';
import 'package:guaca/features/transactions/presentation/widgets/transaction_entry_sheet.dart';

/// El sheet de movimientos calcula y muestra el 4×1000 sugerido en una
/// transferencia, con las exenciones. (La lógica pura está en gmf_test.dart;
/// aquí se prueba el cableado de la UI.)
Account _account(int id, String name, String? institutionCode,
        {bool gmfExempt = false}) =>
    Account(
      id: id,
      name: name,
      type: AccountType.cuentaBancaria,
      institutionCode: institutionCode,
      balance: 5000000,
      archived: false,
      gmfExempt: gmfExempt,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

Future<void> _pump(WidgetTester tester, List<Account> accounts) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        accountsProvider.overrideWith((ref) => Stream.value(accounts)),
        creditsProvider.overrideWith((ref) => Stream.value(const <Credit>[])),
        expenseCategoriesProvider
            .overrideWith((ref) => Stream.value(const <Category>[])),
        incomeCategoriesProvider
            .overrideWith((ref) => Stream.value(const <Category>[])),
        uvtProvider.overrideWith((ref) => Stream.value(52374.0)),
        gmfRateProvider.overrideWith((ref) => Stream.value(0.004)),
      ],
      child: const MaterialApp(
        home: Scaffold(body: TransactionEntrySheet()),
      ),
    ),
  );
  await tester.pumpAndSettle();
  // Cambiar a "Transferencia".
  await tester.tap(find.text('Transfer.'));
  await tester.pumpAndSettle();
  // Entrar el monto.
  await tester.enterText(find.byType(TextFormField).first, '500.000');
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('transferencia a OTRO banco muestra el 4×1000 calculado (\$2.000)',
      (tester) async {
    await _pump(tester, [
      _account(1, 'Bancolombia', 'bancolombia'),
      _account(2, 'Nequi', 'nequi'),
    ]);

    expect(find.text('Cobrar 4×1000'), findsOneWidget);
    expect(find.textContaining('2.000'), findsWidgets);
    // El campo de comisión y el medio también están.
    expect(find.text('Comisión (opcional)'), findsOneWidget);
    expect(find.text('Medio (opcional)'), findsOneWidget);
  });

  testWidgets('transferencia entre cuentas del MISMO banco se marca exenta',
      (tester) async {
    await _pump(tester, [
      _account(1, 'Bancolombia ahorros', 'bancolombia'),
      _account(2, 'Bancolombia corriente', 'bancolombia'),
    ]);

    expect(find.text('Cobrar 4×1000'), findsOneWidget);
    expect(find.textContaining('Exento'), findsOneWidget);
  });
}
