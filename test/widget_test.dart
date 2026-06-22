import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';
import 'package:guaca/main.dart';

void main() {
  testWidgets('La pantalla de Cuentas muestra el estado vacío', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          // Sobrescribimos el provider para no tocar la base de datos real
          // en el test: devolvemos una lista de cuentas vacía.
          accountsProvider
              .overrideWith((ref) => Stream.value(const <Account>[])),
        ],
        child: const GuacaApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Cuentas'), findsOneWidget);
    expect(find.text('Aún no tienes cuentas'), findsOneWidget);
  });
}
