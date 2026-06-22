import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';
import 'package:guaca/features/transactions/data/transaction_view.dart';
import 'package:guaca/features/transactions/presentation/transaction_providers.dart';
import 'package:guaca/main.dart';

void main() {
  testWidgets('La app arranca con navegación de Movimientos y Cuentas',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // Sin tocar la base de datos real: listas vacías.
          accountsProvider
              .overrideWith((ref) => Stream.value(const <Account>[])),
          transactionsProvider
              .overrideWith((ref) => Stream.value(const <TransactionView>[])),
        ],
        child: const GuacaApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Movimientos'), findsWidgets);
    expect(find.text('Cuentas'), findsWidgets);
  });
}
