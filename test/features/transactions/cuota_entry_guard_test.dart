import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';
import 'package:guaca/features/categories/presentation/category_providers.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:guaca/features/transactions/data/transaction_view.dart';
import 'package:guaca/features/transactions/presentation/widgets/transaction_entry_sheet.dart';

Transaction _tx({int? installmentPurchaseId}) => Transaction(
      id: 1,
      type: TransactionType.expense,
      amount: 100000,
      accountId: 1,
      installmentPurchaseId: installmentPurchaseId,
      date: DateTime(2026, 7, 10),
      createdAt: DateTime(2026, 7, 10),
      updatedAt: DateTime(2026, 7, 10),
    );

Account _account() => Account(
      id: 1,
      name: 'Banco',
      type: AccountType.cuentaBancaria,
      institutionCode: null,
      balance: 500000,
      archived: false,
      gmfExempt: false,
      createdAt: DateTime(2026, 1, 1),
      updatedAt: DateTime(2026, 1, 1),
    );

Future<void> _pumpSheet(WidgetTester tester, TransactionView view) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        accountsProvider.overrideWith((ref) => Stream.value([_account()])),
        creditsProvider.overrideWith((ref) => Stream.value(const <Credit>[])),
        expenseCategoriesProvider
            .overrideWith((ref) => Stream.value(const <Category>[])),
        incomeCategoriesProvider
            .overrideWith((ref) => Stream.value(const <Category>[])),
      ],
      child: MaterialApp(
        home: Scaffold(body: TransactionEntrySheet(existing: view)),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  testWidgets(
      'una cuota se abre en SOLO LECTURA (no se puede editar desde el editor genérico)',
      (tester) async {
    final view = TransactionView(
      transaction: _tx(installmentPurchaseId: 5),
      category: null,
      account: null,
    );
    await _pumpSheet(tester, view);

    // Muestra la vista de cuota y NO el formulario de edición.
    expect(find.text('Cuota de una compra a cuotas'), findsOneWidget);
    expect(find.text('Eliminar'), findsOneWidget);
    expect(find.text('Guardar movimiento'), findsNothing);
    // No hay selector de "Pagar con" (que sí reasignaría el lado y rompería el plan).
    expect(find.text('Pagar con'), findsNothing);
  });

  testWidgets('un gasto normal abre el editor completo (no la vista de cuota)',
      (tester) async {
    final view = TransactionView(
      transaction: _tx(),
      category: null,
      account: _account(),
    );
    await _pumpSheet(tester, view);

    expect(find.text('Cuota de una compra a cuotas'), findsNothing);
    expect(find.text('Guardar movimiento'), findsOneWidget);
  });
}
