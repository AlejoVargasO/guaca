import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/features/debts/data/informal_debt_view.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:guaca/features/debts/presentation/debts_screen.dart';

void main() {
  testWidgets('Deudas sin registros muestra el estado vacío', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          creditsProvider.overrideWith((ref) => Stream.value(const <Credit>[])),
          informalDebtsProvider.overrideWith(
              (ref) => const AsyncValue.data(<InformalDebtView>[])),
          usuraConsumoProvider.overrideWith((ref) => Stream.value(0.2879)),
        ],
        child: const MaterialApp(home: DebtsScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sin deudas registradas'), findsOneWidget);
    expect(find.text('Deudas'), findsWidgets); // título
  });
}
