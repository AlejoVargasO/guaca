import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/money/money.dart';

/// Genera exportaciones de los datos del usuario: la promesa de marca de Guaca
/// ("tus datos son tuyos", a diferencia de Mint). Sin esto, desinstalar la app
/// perdía todo sin recurso.
class BackupService {
  final AppDatabase _db;
  BackupService(this._db);

  /// CSV legible de los movimientos (fecha, tipo, monto, cuenta, categoría, nota).
  /// Pensado para abrir en Excel/Sheets.
  Future<String> buildTransactionsCsv() async {
    final txs = await (_db.select(_db.transactions)
          ..orderBy([(t) => OrderingTerm.asc(t.date)]))
        .get();
    final accounts = {for (final a in await _db.select(_db.accounts).get()) a.id: a.name};
    final categories = {
      for (final c in await _db.select(_db.categories).get()) c.id: c.name
    };

    String esc(String v) {
      final needsQuote = v.contains(',') || v.contains('"') || v.contains('\n');
      final body = v.replaceAll('"', '""');
      return needsQuote ? '"$body"' : body;
    }

    final rows = <String>['fecha,tipo,monto,cuenta,categoria,nota'];
    for (final t in txs) {
      final fecha =
          '${t.date.year.toString().padLeft(4, '0')}-${t.date.month.toString().padLeft(2, '0')}-${t.date.day.toString().padLeft(2, '0')}';
      final tipo = t.type.name == 'income' ? 'ingreso' : 'gasto';
      rows.add([
        fecha,
        tipo,
        Money(t.amount).format(),
        esc(accounts[t.accountId] ?? ''),
        esc(t.categoryId == null ? 'Sin categoría' : (categories[t.categoryId] ?? '')),
        esc(t.note ?? ''),
      ].join(','));
    }
    return rows.join('\n');
  }

  /// Respaldo COMPLETO en JSON (todas las tablas), para no perder nada y poder
  /// migrar de teléfono. Usa el `toJson()` que genera Drift en cada fila.
  Future<String> buildJsonBackup() async {
    Future<List<Map<String, dynamic>>> dump(TableInfo table) async {
      final rows = await _db.select(table).get();
      return [for (final r in rows) (r as dynamic).toJson() as Map<String, dynamic>];
    }

    final data = {
      'app': 'guaca',
      'schemaVersion': _db.schemaVersion,
      'accounts': await dump(_db.accounts),
      'categories': await dump(_db.categories),
      'transactions': await dump(_db.transactions),
      'budgets': await dump(_db.budgets),
      'credits': await dump(_db.credits),
      'informalDebts': await dump(_db.informalDebts),
      'informalDebtEntries': await dump(_db.informalDebtEntries),
      'financialParameters': await dump(_db.financialParameters),
      'userSettings': await dump(_db.userSettings),
    };
    return const JsonEncoder.withIndent('  ').convert(data);
  }
}
