import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/features/debts/data/credit_payments_repository.dart';
import 'package:guaca/features/debts/presentation/credit_payments_screen.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  // DateFormat('d MMM y', 'es') necesita el locale inicializado en un test de
  // widgets con MaterialApp desnudo (lección Etapa 4).
  setUpAll(() => initializeDateFormatting('es', null));

  // El año de los totales es el del reloj (la pantalla usa DateTime.now()).
  final now = DateTime.now();

  Account account() => Account(
        id: 1,
        name: 'Bancolombia',
        type: AccountType.cuentaBancaria,
        balance: 1000000,
        archived: false,
        gmfExempt: false,
        createdAt: now,
        updatedAt: now,
      );

  Credit visa() => Credit(
        id: 5,
        type: CreditType.creditCard,
        name: 'Visa',
        currentBalance: 300000,
        tasaEa: 0.28,
        isPaid: false,
        createdAt: now,
        updatedAt: now,
      );

  Transaction payment({
    required int id,
    required int amount,
    required DateTime date,
  }) =>
      Transaction(
        id: id,
        type: TransactionType.transfer,
        amount: amount,
        accountId: 1,
        toCreditId: 5,
        date: date,
        createdAt: now,
        updatedAt: now,
      );

  Future<void> pumpScreen(
    WidgetTester tester,
    List<CreditPaymentView> views,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          creditPaymentsProvider
              .overrideWith((ref, creditId) => Stream.value(views)),
        ],
        child: MaterialApp(home: CreditPaymentsScreen(credit: visa())),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('Ver pagos: totales del año, desglose por pago y pagos viejos',
      (tester) async {
    final views = [
      // El pago nuevo, con desglose: $100.000 = $90.000 capital + $10.000 interés.
      CreditPaymentView(
        transaction: payment(id: 2, amount: 100000, date: now),
        split: CreditPayment(
          id: 1,
          creditId: 5,
          transactionId: 2,
          amount: 100000,
          interestPortion: 10000,
          balanceBefore: 500000,
          paidAt: now,
          createdAt: now,
        ),
        fromAccount: account(),
      ),
      // Un pago "viejo" (anterior a la v17), sin desglose, del mismo año.
      CreditPaymentView(
        transaction:
            payment(id: 1, amount: 70000, date: DateTime(now.year, 6, 1)),
        split: null,
        fromAccount: account(),
      ),
    ];

    await pumpScreen(tester, views);

    expect(find.text('Pagos de Visa'), findsOneWidget);
    // Totales del año: pagado = 170.000; capital/interés solo del pago nuevo.
    expect(find.text('En ${now.year}'), findsOneWidget);
    expect(find.text(Money(170000).format()), findsOneWidget);
    expect(find.text(Money(90000).format()), findsOneWidget);
    expect(find.text(Money(10000).format()), findsOneWidget);
    // La nota avisa del pago sin desglose, y su fila lo dice.
    expect(find.textContaining('no tiene'), findsOneWidget);
    expect(find.textContaining('Sin desglose'), findsOneWidget);
    // El desglose del pago nuevo, con su origen.
    expect(
      find.textContaining('Capital ${Money(90000).format()} · '
          'Interés ${Money(10000).format()}'),
      findsOneWidget,
    );
    expect(find.textContaining('desde Bancolombia'), findsNWidgets(2));
  });

  testWidgets(
      'con pagos solo de un año anterior, los totales muestran ESE año '
      'y el rótulo "estimado" sigue visible', (tester) async {
    final lastYear = now.year - 1;
    final views = [
      CreditPaymentView(
        transaction:
            payment(id: 1, amount: 50000, date: DateTime(lastYear, 11, 10)),
        split: CreditPayment(
          id: 1,
          creditId: 5,
          transactionId: 1,
          amount: 50000,
          interestPortion: 5000,
          balanceBefore: 200000,
          paidAt: DateTime(lastYear, 11, 10),
          createdAt: now,
        ),
        fromAccount: account(),
      ),
    ];
    await pumpScreen(tester, views);
    // En enero la pregunta "¿cuánto interés pagué el año pasado?" sigue
    // teniendo respuesta (review Slice 4): el año de los totales es el último
    // año CON pagos, no el del calendario.
    expect(find.text('En $lastYear'), findsOneWidget);
    expect(find.textContaining('estimado'), findsOneWidget);
  });

  testWidgets('Ver pagos sin pagos muestra el estado vacío', (tester) async {
    await pumpScreen(tester, const []);
    expect(find.textContaining('Aún no hay pagos'), findsOneWidget);
  });
}
