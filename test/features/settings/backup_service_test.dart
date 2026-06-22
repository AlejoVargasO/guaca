import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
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
            accountId: accountId,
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
          accountId: accountId,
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

  test('el respaldo JSON incluye todas las tablas y es JSON válido', () async {
    await db.into(db.accounts).insert(
          AccountsCompanion.insert(name: 'Nequi', type: AccountType.billetera),
        );
    final json = await service.buildJsonBackup();
    final data = jsonDecode(json) as Map<String, dynamic>;
    expect(data['app'], 'guaca');
    expect(data['accounts'], isList);
    expect((data['accounts'] as List).length, 1);
    expect(data.containsKey('credits'), isTrue);
    expect(data.containsKey('financialParameters'), isTrue);
  });
}
