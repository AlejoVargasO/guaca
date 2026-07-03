import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/settings/data/backup_service.dart';

void main() {
  late AppDatabase db;
  late BackupService service;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    service = BackupService(db);
  });
  tearDown(() => db.close());

  test('el CSV de movimientos tiene encabezado y una fila por movimiento',
      () async {
    final accountId = await db.into(db.accounts).insert(
          AccountsCompanion.insert(name: 'Efectivo', type: AccountType.efectivo),
        );
    await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            type: TransactionType.expense,
            amount: 30000,
            accountId: Value(accountId),
            date: DateTime(2026, 6, 10),
            note: const Value('almuerzo, con coma'),
          ),
        );

    final csv = await service.buildTransactionsCsv();
    final lines = csv.split('\n');
    expect(lines.first, 'fecha,tipo,monto,cuenta,categoria,nota');
    expect(lines.length, 2);
    expect(lines[1], contains('2026-06-10'));
    expect(lines[1], contains('gasto'));
    expect(lines[1], contains('Efectivo'));
    // La nota con coma va entre comillas (CSV válido).
    expect(lines[1], contains('"almuerzo, con coma"'));
    // El monto es un entero plano con signo (gasto negativo), no '$30.000' (N50).
    expect(lines[1].split(',')[2], '-30000');
  });

  test('CSV: monto numérico con signo y notas con fórmula neutralizadas (N50/N32)',
      () async {
    final accountId = await db.into(db.accounts).insert(
          AccountsCompanion.insert(name: 'Efectivo', type: AccountType.efectivo),
        );
    await db.into(db.transactions).insert(TransactionsCompanion.insert(
          type: TransactionType.income,
          amount: 1200000,
          accountId: Value(accountId),
          date: DateTime(2026, 6, 1),
          note: const Value('=HYPERLINK("http://x")'),
        ));

    final csv = await service.buildTransactionsCsv();
    final row = csv.split('\n')[1];
    // Ingreso → monto positivo plano.
    expect(row.split(',')[0], '2026-06-01');
    expect(row, contains(',1200000,'));
    // La nota con '=' se prefija con apóstrofo para que Excel no la evalúe.
    expect(row, contains("'=HYPERLINK"));
  });

  test('CSV: una transferencia sale como tipo transferencia, monto sin signo y '
      'destino en la columna categoría', () async {
    final origen = await db.into(db.accounts).insert(
          AccountsCompanion.insert(name: 'Banco', type: AccountType.cuentaBancaria),
        );
    final destino = await db.into(db.accounts).insert(
          AccountsCompanion.insert(name: 'Efectivo', type: AccountType.efectivo),
        );
    await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            type: TransactionType.transfer,
            amount: 50000,
            accountId: Value(origen),
            toAccountId: Value(destino),
            date: DateTime(2026, 6, 5),
          ),
        );

    final row = (await service.buildTransactionsCsv()).split('\n')[1];
    final cols = row.split(',');
    expect(cols[1], 'transferencia');
    // Monto positivo plano: una transferencia no tiene signo de flujo.
    expect(cols[2], '50000');
    expect(cols[3], 'Banco'); // cuenta origen
    expect(cols[4], '→ Efectivo'); // destino en la columna categoría
  });

  test('CSV: una transferencia con destino borrado (toAccountId null) no rompe',
      () async {
    final origen = await db.into(db.accounts).insert(
          AccountsCompanion.insert(name: 'Banco', type: AccountType.cuentaBancaria),
        );
    await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            type: TransactionType.transfer,
            amount: 50000,
            accountId: Value(origen),
            date: DateTime(2026, 6, 5), // toAccountId queda en NULL
          ),
        );

    final row = (await service.buildTransactionsCsv()).split('\n')[1];
    final cols = row.split(',');
    expect(cols[1], 'transferencia');
    expect(cols[4], ''); // categoría vacía cuando no hay destino
  });

  test('CSV: un gasto con tarjeta muestra la tarjeta en la columna cuenta',
      () async {
    final cardId = await db.into(db.credits).insert(
          CreditsCompanion.insert(
            type: CreditType.creditCard,
            name: 'Visa',
            currentBalance: 0,
            tasaEa: 0.28,
          ),
        );
    await db.into(db.transactions).insert(
          TransactionsCompanion.insert(
            type: TransactionType.expense,
            amount: 80000,
            creditId: Value(cardId), // gasto con tarjeta: sin cuenta
            date: DateTime(2026, 6, 12),
          ),
        );

    final row = (await service.buildTransactionsCsv()).split('\n')[1];
    final cols = row.split(',');
    expect(cols[1], 'gasto');
    expect(cols[2], '-80000'); // gasto negativo
    expect(cols[3], 'Visa'); // la tarjeta va en la columna "cuenta"
  });

  test('el respaldo JSON cubre TODAS las tablas del esquema (por construcción)',
      () async {
    await db.into(db.accounts).insert(
          AccountsCompanion.insert(name: 'Nequi', type: AccountType.billetera),
        );
    final json = await service.buildJsonBackup();
    final data = jsonDecode(json) as Map<String, dynamic>;
    expect(data['app'], 'guaca');
    expect(data['schemaVersion'], db.schemaVersion);
    // Cada tabla declarada en el esquema tiene su clave en el respaldo: una
    // tabla nueva jamás puede volver a quedarse fuera en silencio (antes el
    // mapa se enumeraba a mano y 5 tablas faltaban — review Slice 4).
    for (final table in db.allTables) {
      expect(data.containsKey(table.actualTableName), isTrue,
          reason: 'falta la tabla ${table.actualTableName} en el respaldo');
    }
    expect(data['accounts'], isList);
    expect((data['accounts'] as List).length, 1);
    // El dato irreconstruible del Slice 4 viaja en el respaldo.
    expect(data.containsKey('credit_payments'), isTrue);
  });
}
