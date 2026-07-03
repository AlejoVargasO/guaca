import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/settings/data/backup_service.dart';
import 'package:guaca/features/transactions/data/transaction_repository.dart';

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

  group('restaurar respaldo (N19)', () {
    test('roundtrip: exportar → restaurar en una BD nueva conserva todo',
        () async {
      // Datos con FKs de todos los niveles: cuenta, tarjeta, pago (con su
      // desglose credit_payments) y un ajuste.
      final txRepo = TransactionRepository(db);
      final accId = await db.into(db.accounts).insert(AccountsCompanion.insert(
          name: 'Bancolombia',
          type: AccountType.cuentaBancaria,
          balance: const Value(1000000)));
      final cardId = await db.into(db.credits).insert(CreditsCompanion.insert(
          type: CreditType.creditCard,
          name: 'Visa',
          currentBalance: 500000,
          tasaEa: 0.28));
      await txRepo.createTransfer(
          amount: 200000,
          fromAccountId: accId,
          toCreditId: cardId,
          date: DateTime(2026, 6, 15));
      await db.into(db.userSettings).insert(
          UserSettingsCompanion.insert(key: 'tutorial.completed', value: 'true'));

      final json = await service.buildJsonBackup();

      // BD destino "de teléfono nuevo" (trae el seed de categorías/parámetros).
      final db2 = AppDatabase(NativeDatabase.memory());
      addTearDown(db2.close);
      await db2.select(db2.categories).get(); // fuerza el seed
      final summary = await BackupService(db2).restoreJsonBackup(json);

      expect(summary.accounts, 1);
      expect(summary.transactions, 1);
      final acc2 = await db2.select(db2.accounts).get();
      expect(acc2.single.name, 'Bancolombia');
      expect(acc2.single.balance, 800000); // post-pago
      final credit2 = await db2.select(db2.credits).get();
      expect(credit2.single.currentBalance, 300000);
      // La foto del desglose (irreconstruible) también viajó.
      final split2 = await db2.select(db2.creditPayments).get();
      expect(split2.single.balanceBefore, 500000);
      // El seed previo del destino NO se mezcló: las categorías son las del
      // respaldo (mismo conteo que la BD origen).
      final catsOrigin = (await db.select(db.categories).get()).length;
      expect((await db2.select(db2.categories).get()).length, catsOrigin);
      // Y el ajuste llegó.
      final s2 = await db2.select(db2.userSettings).get();
      expect(s2.single.value, 'true');
    });

    test('restaurar REEMPLAZA los datos existentes (no mezcla)', () async {
      await db.into(db.accounts).insert(AccountsCompanion.insert(
          name: 'Vieja', type: AccountType.efectivo));
      final json = await service.buildJsonBackup();
      // Tras exportar, aparece otra cuenta que NO está en el respaldo.
      await db.into(db.accounts).insert(AccountsCompanion.insert(
          name: 'Nueva post-respaldo', type: AccountType.billetera));

      await service.restoreJsonBackup(json);
      final names = (await db.select(db.accounts).get()).map((a) => a.name);
      expect(names, ['Vieja']);
    });

    test('rechaza un respaldo de una versión más nueva y no toca nada',
        () async {
      await db.into(db.accounts).insert(
          AccountsCompanion.insert(name: 'Mía', type: AccountType.efectivo));
      final json = jsonEncode({
        'app': 'guaca',
        'schemaVersion': db.schemaVersion + 1,
        'accounts': <Object>[],
      });
      await expectLater(
          service.restoreJsonBackup(json), throwsFormatException);
      expect((await db.select(db.accounts).get()).length, 1);
    });

    test('rechaza un respaldo pre-v12 (tarjetas vivían como cuentas)', () async {
      // Restaurar crudo re-introduciría la semántica de signo rota (N1).
      final json = jsonEncode(
          {'app': 'guaca', 'schemaVersion': 11, 'accounts': <Object>[]});
      await expectLater(service.restoreJsonBackup(json), throwsFormatException);
    });

    test('una sección con formato inesperado se rechaza SIN borrar nada',
        () async {
      await db.into(db.accounts).insert(AccountsCompanion.insert(
          name: 'Intacta2', type: AccountType.efectivo));
      final json = jsonEncode({
        'app': 'guaca',
        'schemaVersion': db.schemaVersion,
        'transactions': {'no': 'es una lista'},
      });
      await expectLater(service.restoreJsonBackup(json), throwsFormatException);
      expect((await db.select(db.accounts).get()).length, 1);
    });

    test('a un respaldo v12–v15 se le re-siembran la categoría de cargos y gmf.rate',
        () async {
      final json = jsonEncode({
        'app': 'guaca',
        'schemaVersion': 12,
        'accounts': <Object>[],
        'categories': <Object>[],
        'financialParameters': <Object>[],
      });
      await service.restoreJsonBackup(json);
      final fee = await (db.select(db.categories)
            ..where((c) => c.name.equals('Comisiones y cargos')))
          .get();
      expect(fee.length, 1);
      final gmf = await (db.select(db.financialParameters)
            ..where((p) => p.key.equals('gmf.rate')))
          .get();
      expect(gmf.single.value, 0.004);
    });

    test('rechaza un archivo que no es de Guaca', () async {
      await expectLater(
          service.restoreJsonBackup('{"app":"otra"}'), throwsFormatException);
      await expectLater(
          service.restoreJsonBackup('no es json'), throwsFormatException);
    });

    test('un respaldo legacy (claves camelCase, sin gmfExempt) restaura',
        () async {
      final legacy = jsonEncode({
        'app': 'guaca',
        'schemaVersion': 15,
        'accounts': [
          {
            'id': 1,
            'name': 'Banco viejo',
            'type': 'cuentaBancaria',
            'balance': 123456,
            'archived': false,
            // sin gmfExempt: columna nueva de la v16
            'createdAt': '2026-01-01T00:00:00.000',
            'updatedAt': '2026-01-01T00:00:00.000',
          }
        ],
        'userSettings': [
          {'key': 'income.monthly', 'value': '2500000'}
        ],
        'financialParameters': <Object>[],
      });
      final summary = await service.restoreJsonBackup(legacy);
      expect(summary.accounts, 1);
      final acc = (await db.select(db.accounts).get()).single;
      expect(acc.name, 'Banco viejo');
      expect(acc.gmfExempt, isFalse); // default parcheado
      expect((await db.select(db.userSettings).get()).single.value, '2500000');
    });

    test('un respaldo v13–v16 con cuotas MSI y sin la tabla de planes restaura '
        '(la referencia colgante se sanea a null)', () async {
      // La era pre-allTables exportaba transactions con installmentPurchaseId
      // pero SIN installment_purchases: la FK colgante reventaba el commit y
      // el respaldo legítimo quedaba inservible (auditoría final M10).
      final legacy = jsonEncode({
        'app': 'guaca',
        'schemaVersion': 14,
        'accounts': [
          {
            'id': 1,
            'name': 'Banco',
            'type': 'cuentaBancaria',
            'balance': 900000,
            'archived': false,
            'createdAt': '2026-01-01T00:00:00.000',
            'updatedAt': '2026-01-01T00:00:00.000',
          }
        ],
        'transactions': [
          {
            'id': 1,
            'type': 'expense',
            'amount': 100000,
            'accountId': 1,
            'installmentPurchaseId': 7, // el plan NO viene en el archivo
            'date': '2026-05-15T00:00:00.000',
            'createdAt': '2026-05-15T00:00:00.000',
            'updatedAt': '2026-05-15T00:00:00.000',
          }
        ],
      });
      await service.restoreJsonBackup(legacy);
      final tx = (await db.select(db.transactions).get()).single;
      expect(tx.amount, 100000);
      // Mismo destino que el ON DELETE SET NULL: queda como gasto normal.
      expect(tx.installmentPurchaseId, null);
    });

    test('si el respaldo SÍ trae el plan, la referencia de la cuota se conserva',
        () async {
      final json = jsonEncode({
        'app': 'guaca',
        'schemaVersion': db.schemaVersion,
        'accounts': [
          {
            'id': 1,
            'name': 'Banco',
            'type': 'cuentaBancaria',
            'balance': 900000,
            'archived': false,
            'gmfExempt': false,
            'createdAt': '2026-01-01T00:00:00.000',
            'updatedAt': '2026-01-01T00:00:00.000',
          }
        ],
        'credits': [
          {
            'id': 3,
            'type': 'creditCard',
            'name': 'Visa',
            'currentBalance': 0,
            'tasaEa': 0.28,
            'isPaid': false,
            'createdAt': '2026-01-01T00:00:00.000',
            'updatedAt': '2026-01-01T00:00:00.000',
          }
        ],
        'installment_purchases': [
          {
            'id': 7,
            'creditId': 3,
            'description': 'Nevera',
            'principal': 1200000,
            'installments': 12,
            'installmentsPaid': 1,
            'tasaEa': 0.0,
            'purchaseDate': '2026-04-01T00:00:00.000',
            'isSettled': false,
            'createdAt': '2026-04-01T00:00:00.000',
            'updatedAt': '2026-04-01T00:00:00.000',
          }
        ],
        'transactions': [
          {
            'id': 1,
            'type': 'expense',
            'amount': 100000,
            'accountId': 1,
            'installmentPurchaseId': 7,
            'date': '2026-05-15T00:00:00.000',
            'createdAt': '2026-05-15T00:00:00.000',
            'updatedAt': '2026-05-15T00:00:00.000',
          }
        ],
      });
      await service.restoreJsonBackup(json);
      final tx = (await db.select(db.transactions).get()).single;
      expect(tx.installmentPurchaseId, 7);
    });

    test('una fila corrupta hace rollback total: los datos actuales quedan',
        () async {
      await db.into(db.accounts).insert(
          AccountsCompanion.insert(name: 'Intacta', type: AccountType.efectivo));
      final broken = jsonEncode({
        'app': 'guaca',
        'schemaVersion': db.schemaVersion,
        'accounts': [
          {'id': 'no-es-un-int', 'name': 'Rota'}
        ],
      });
      await expectLater(service.restoreJsonBackup(broken), throwsA(anything));
      // La transacción revirtió el borrado inicial: nada se perdió.
      expect((await db.select(db.accounts).get()).single.name, 'Intacta');
    });
  });
}
