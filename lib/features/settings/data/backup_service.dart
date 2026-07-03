import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:guaca/core/database/app_database.dart';

/// Serializa los `DateTime` como ISO8601 legible (`2026-06-22T...`) en vez del
/// epoch entero opaco que usa Drift por defecto, para que el respaldo JSON sea
/// legible (N33). El resto delega en el serializador por defecto.
class _ReadableDateSerializer extends ValueSerializer {
  final ValueSerializer _inner = const ValueSerializer.defaults();
  @override
  T fromJson<T>(dynamic json) => _inner.fromJson<T>(json);
  @override
  dynamic toJson<T>(T value) =>
      value is DateTime ? value.toIso8601String() : _inner.toJson<T>(value);
}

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
    // Tras la unificación N36/N37 el "lado" de un movimiento puede ser una
    // tarjeta (gasto con tarjeta o pago de tarjeta), no una cuenta.
    final credits = {
      for (final c in await _db.select(_db.credits).get()) c.id: c.name
    };

    String esc(String v) {
      // Mitiga la inyección de fórmulas (CWE-1236): Excel/Sheets EVALÚAN una
      // celda que empieza por = + - @ (o tab/CR). Prefijamos un apóstrofo para
      // neutralizarla en columnas de texto libre (cuenta/categoría/nota). N32.
      var s = v;
      if (s.isNotEmpty && '=+-@\t\r'.contains(s[0])) s = "'$s";
      final needsQuote =
          s.contains(',') || s.contains('"') || s.contains('\n');
      final body = s.replaceAll('"', '""');
      return needsQuote ? '"$body"' : body;
    }

    // El nombre del "lado" de un movimiento: la cuenta o, si no hay (gasto/pago
    // con tarjeta), la tarjeta. '' si ninguna (p. ej. destino borrado).
    String sideName(int? accountId, int? creditId) =>
        accounts[accountId] ?? credits[creditId] ?? '';

    final rows = <String>['fecha,tipo,monto,cuenta,categoria,nota'];
    for (final t in txs) {
      final fecha =
          '${t.date.year.toString().padLeft(4, '0')}-${t.date.month.toString().padLeft(2, '0')}-${t.date.day.toString().padLeft(2, '0')}';
      final String tipo;
      final String monto;
      final String categoria;
      if (t.type.name == 'transfer') {
        // Transferencia entre cuentas: ni ingreso ni gasto (no infla el flujo).
        // Monto positivo (es un traslado, no tiene signo de flujo) y el destino
        // va en la columna "categoria", que en transferencias no aplica.
        tipo = 'transferencia';
        monto = t.amount.toString();
        // El destino es una cuenta o —en un pago de tarjeta— la tarjeta destino.
        final destino = sideName(t.toAccountId, t.toCreditId);
        categoria = destino.isEmpty ? '' : '→ $destino';
      } else {
        final isIncome = t.type.name == 'income';
        tipo = isIncome ? 'ingreso' : 'gasto';
        // Entero plano con signo (ingreso +, gasto −), no el formato de pantalla
        // '$1.200.000' que Excel/Sheets leen como texto y no se puede sumar (N50).
        monto = (isIncome ? t.amount : -t.amount).toString();
        categoria = t.categoryId == null
            ? 'Sin categoría'
            : (categories[t.categoryId] ?? '');
      }
      rows.add([
        fecha,
        tipo,
        monto,
        // Columna "cuenta": la cuenta o, en un gasto con tarjeta, la tarjeta.
        esc(sideName(t.accountId, t.creditId)),
        esc(categoria),
        esc(t.note ?? ''),
      ].join(','));
    }
    return rows.join('\n');
  }

  /// Respaldo COMPLETO en JSON (todas las tablas) para guardar o compartir una
  /// copia de tus datos. Las fechas salen en ISO8601 legible (N33).
  ///
  /// Itera `allTables` (clave = nombre SQL de la tabla) para que "todas las
  /// tablas" sea verdad POR CONSTRUCCIÓN: antes el mapa se enumeraba a mano y
  /// cinco tablas (recurring_rules, goals, installment_purchases,
  /// net_worth_snapshots, credit_payments) se habían quedado fuera — con datos
  /// irreconstruibles, como las fotos de patrimonio y de desglose de pagos
  /// (review Slice 4). No hay importador todavía (N19), así que renombrar las
  /// claves al nombre SQL no rompe nada; cuando exista, restaurar respetando
  /// las FKs (transactions/credits antes que credit_payments).
  Future<String> buildJsonBackup() async {
    final serializer = _ReadableDateSerializer();
    Future<List<Map<String, dynamic>>> dump(TableInfo table) async {
      final rows = await _db.select(table).get();
      return [
        for (final r in rows)
          (r as dynamic).toJson(serializer: serializer) as Map<String, dynamic>
      ];
    }

    final data = <String, dynamic>{
      'app': 'guaca',
      'schemaVersion': _db.schemaVersion,
      for (final table in _db.allTables)
        table.actualTableName: await dump(table),
    };
    return const JsonEncoder.withIndent('  ').convert(data);
  }
}
