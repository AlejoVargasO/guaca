import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/default_categories.dart';

/// Serializa los `DateTime` como ISO8601 legible (`2026-06-22T...`) en vez del
/// epoch entero opaco que usa Drift por defecto, para que el respaldo JSON sea
/// legible (N33). Al LEER acepta ambos formatos (ISO string o epoch entero):
/// así el restaurador procesa cualquier respaldo. El resto delega en el
/// serializador por defecto.
class _ReadableDateSerializer extends ValueSerializer {
  final ValueSerializer _inner = const ValueSerializer.defaults();
  @override
  T fromJson<T>(dynamic json) {
    if (json is String && (T == DateTime || T.toString() == 'DateTime?')) {
      return DateTime.parse(json) as T;
    }
    return _inner.fromJson<T>(json);
  }

  @override
  dynamic toJson<T>(T value) =>
      value is DateTime ? value.toIso8601String() : _inner.toJson<T>(value);
}

/// Error de restauración con mensaje EN ESPAÑOL apto para mostrarse tal cual.
/// Extiende FormatException para que un llamador genérico lo trate igual, pero
/// la UI lo distingue: cualquier otra excepción (UTF-8 roto, fecha corrupta)
/// se muestra con el copy genérico tranquilizador, no en inglés (review F3).
class RestoreException extends FormatException {
  const RestoreException(super.message);
}

/// Resumen de una restauración: cuántas filas entraron por tabla (clave = nombre
/// SQL). Para el mensaje de éxito de la UI.
class RestoreSummary {
  final Map<String, int> rowsByTable;
  const RestoreSummary(this.rowsByTable);

  int get transactions => rowsByTable['transactions'] ?? 0;
  int get accounts => rowsByTable['accounts'] ?? 0;
  int get total => rowsByTable.values.fold(0, (a, b) => a + b);
}

/// Genera exportaciones de los datos del usuario: la promesa de marca de Guaca
/// ("tus datos son tuyos", a diferencia de Mint). Sin esto, desinstalar la app
/// perdía todo sin recurso.
class BackupService {
  final AppDatabase _db;
  BackupService(this._db);

  /// Candado global: `true` mientras hay una restauración en curso (desde que
  /// se abre el picker — que manda la app a segundo plano y el RESUME dispara
  /// los motores — hasta terminar). Los barridos (recurrencias, cuota de
  /// manejo) lo consultan y se saltan la pasada: escribir calendarios/saldos
  /// del mundo viejo sobre datos recién restaurados corrompía en silencio
  /// (review F3). El re-barrido post-restore cubre lo saltado.
  static bool restoreInFlight = false;

  /// CSV legible de los movimientos (fecha, tipo, monto, cuenta, categoría, nota).
  /// Pensado para abrir en Excel/Sheets.
  Future<String> buildTransactionsCsv() async {
    // Foto atómica de las 4 lecturas (misma razón que buildJsonBackup, L21).
    late final List<Transaction> txs;
    late final Map<int, String> accounts;
    late final Map<int, String> categories;
    late final Map<int, String> credits;
    await _db.transaction(() async {
      txs = await (_db.select(
        _db.transactions,
      )..orderBy([(t) => OrderingTerm.asc(t.date)])).get();
      accounts = {
        for (final a in await _db.select(_db.accounts).get()) a.id: a.name,
      };
      categories = {
        for (final c in await _db.select(_db.categories).get()) c.id: c.name,
      };
      // Tras la unificación N36/N37 el "lado" de un movimiento puede ser una
      // tarjeta (gasto con tarjeta o pago de tarjeta), no una cuenta.
      credits = {
        for (final c in await _db.select(_db.credits).get()) c.id: c.name,
      };
    });

    String esc(String v) {
      // Mitiga la inyección de fórmulas (CWE-1236): Excel/Sheets EVALÚAN una
      // celda que empieza por = + - @ (o tab/CR). Prefijamos un apóstrofo para
      // neutralizarla en columnas de texto libre (cuenta/categoría/nota). N32.
      var s = v;
      if (s.isNotEmpty && '=+-@\t\r'.contains(s[0])) s = "'$s";
      final needsQuote = s.contains(',') || s.contains('"') || s.contains('\n');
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
      rows.add(
        [
          fecha,
          tipo,
          monto,
          // Columna "cuenta": la cuenta o, en un gasto con tarjeta, la tarjeta.
          esc(sideName(t.accountId, t.creditId)),
          esc(categoria),
          esc(t.note ?? ''),
        ].join(','),
      );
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
          (r as dynamic).toJson(serializer: serializer) as Map<String, dynamic>,
      ];
    }

    // La foto es ATÓMICA: las lecturas de todas las tablas van en UNA
    // transacción, como el restore. Sin esto, un barrido concurrente (el motor
    // de recurrencias o la cuota de manejo escriben movimiento + saldo juntos)
    // podía colarse entre dos tablas y dejar un respaldo con el saldo
    // post-cobro pero sin su movimiento (auditoría final L21).
    final data = await _db.transaction(
      () async => <String, dynamic>{
        'app': 'guaca',
        'schemaVersion': _db.schemaVersion,
        for (final table in _db.allTables)
          table.actualTableName: await dump(table),
      },
    );
    return const JsonEncoder.withIndent('  ').convert(data);
  }

  /// Valida un respaldo SIN tocar la base y devuelve sus tablas normalizadas
  /// (clave = nombre SQL). Lanza [RestoreException] con mensaje mostrable si el
  /// archivo no sirve — la UI lo llama ANTES del diálogo destructivo, para que
  /// nadie confirme un reemplazo que va a fallar (review F3).
  Map<String, List<dynamic>> inspectBackup(String json) {
    final dynamic decoded;
    try {
      decoded = jsonDecode(json);
    } on FormatException {
      throw const RestoreException(
        'El archivo no es un respaldo válido de Guaca.',
      );
    }
    if (decoded is! Map<String, dynamic> || decoded['app'] != 'guaca') {
      throw const RestoreException(
        'El archivo no es un respaldo válido de Guaca.',
      );
    }
    final version = decoded['schemaVersion'];
    if (version is! int) {
      // Sin versión legible NO es "más nuevo": es un archivo dañado/editado.
      throw const RestoreException(
        'El archivo no es un respaldo válido de Guaca.',
      );
    }
    if (version > _db.schemaVersion) {
      throw const RestoreException(
        'Este respaldo es de una versión más nueva de Guaca. '
        'Actualiza la app y vuelve a intentarlo.',
      );
    }
    // Pre-v12 las tarjetas vivían como CUENTAS (tarjetaCredito) con el signo
    // invertido: restaurarlas crudas re-introduciría la corrupción de dinero
    // que la migración 2b arregló (N1/N36-N37). Sin usuarios reales pre-v12,
    // rechazar es lo honesto (review F3, HIGH).
    if (version < 12) {
      throw const RestoreException(
        'Este respaldo es de una versión demasiado antigua de Guaca y no se '
        'puede restaurar con seguridad.',
      );
    }

    // Normaliza claves viejas (camelCase) al nombre SQL actual y valida la
    // ESTRUCTURA completa: una sección que no sea lista o una fila que no sea
    // objeto = archivo dañado → se rechaza ANTES de borrar nada (nada de
    // omitir en silencio y reportar "éxito" con 0 filas — review F3).
    final data = <String, List<dynamic>>{};
    decoded.forEach((key, value) {
      if (key == 'app' || key == 'schemaVersion') return;
      if (value is! List) {
        throw RestoreException(
          'El respaldo está dañado: la sección "$key" no tiene el formato '
          'esperado.',
        );
      }
      for (final row in value) {
        if (row is! Map<String, dynamic>) {
          throw RestoreException(
            'El respaldo está dañado: una fila de "$key" no tiene el '
            'formato esperado.',
          );
        }
      }
      data[_legacyKeys[key] ?? key] = value;
    });
    return data;
  }

  /// Claves de respaldos VIEJOS (antes se enumeraban a mano en camelCase) →
  /// nombre SQL actual. Un respaldo viejo restaura lo que trae.
  static const _legacyKeys = {
    'informalDebts': 'informal_debts',
    'informalDebtEntries': 'informal_debt_entries',
    'financialParameters': 'financial_parameters',
    'userSettings': 'user_settings',
  };

  /// **Restaura** un respaldo JSON (N19): REEMPLAZA todos los datos actuales por
  /// los del respaldo, en UNA transacción (si algo falla, no queda nada a
  /// medias). Pensado para el cambio de teléfono: exportar → mover el archivo →
  /// restaurar.
  ///
  /// Reglas:
  /// - Solo respaldos de Guaca (`app: 'guaca'`) con `schemaVersion` ≤ la actual
  ///   (uno de una versión MÁS NUEVA se rechaza con mensaje claro; uno más viejo
  ///   entra: las columnas nuevas son nullable/por defecto y las tablas que el
  ///   respaldo no traiga quedan vacías).
  /// - Borra hijos→padres e inserta padres→hijos (los ids del respaldo se
  ///   conservan, así las FKs cuadran); además difiere la verificación de FKs al
  ///   commit (cinturón y tirantes).
  Future<RestoreSummary> restoreJsonBackup(String json) async {
    final data = inspectBackup(json);

    final s = _ReadableDateSerializer();
    List<Map<String, dynamic>> rows(String table) => [
      for (final r in data[table] ?? const [])
        if (r is Map<String, dynamic>) r,
    ];

    final counts = <String, int>{};
    await _db.transaction(() async {
      // Difiere las FKs al commit: dentro de la transacción el orden ya es
      // seguro, pero un respaldo raro (p. ej. legacy sin alguna tabla padre de
      // una fila huérfana) falla ATÓMICAMENTE al commit, no a mitad.
      await _db.customStatement('PRAGMA defer_foreign_keys = ON');

      // 1) Vaciar TODO, hijos antes que padres.
      for (final table in <TableInfo<Table, dynamic>>[
        _db.creditPayments,
        _db.netWorthSnapshots,
        _db.transactions,
        _db.installmentPurchases,
        _db.goals,
        _db.recurringRules,
        _db.budgets,
        _db.informalDebtEntries,
        _db.informalDebts,
        _db.credits,
        _db.userSettings,
        _db.financialParameters,
        _db.accounts,
        _db.categories,
      ]) {
        await _db.delete(table).go();
      }

      // 2) Insertar padres antes que hijos, conservando ids. En batch (una
      // pasada por tabla): miles de movimientos restauran en milisegundos, no
      // en segundos de un insert awaited por fila (review F3).
      Future<void> restore<D extends Insertable<D>>(
        TableInfo<Table, D> table,
        D Function(Map<String, dynamic>) parse,
      ) async {
        final List<D> parsed;
        try {
          parsed = [for (final raw in rows(table.actualTableName)) parse(raw)];
        } catch (_) {
          // Tipos rotos dentro de una fila: mensaje en ESPAÑOL y tranquilizador
          // (el rollback de la transacción garantiza que es verdad).
          throw const RestoreException(
            'No se pudo restaurar. El archivo puede estar dañado; tus datos '
            'actuales no se tocaron.',
          );
        }
        await _db.batch((b) => b.insertAll(table, parsed));
        counts[table.actualTableName] = parsed.length;
      }

      await restore(_db.categories, (m) => Category.fromJson(m, serializer: s));
      // Compatibilidad con respaldos viejos: `gmfExempt` (v16) es la única
      // columna NO nullable añadida después de crear su tabla — sin este
      // default el fromJson de un respaldo pre-v16 revienta.
      await restore(
        _db.accounts,
        (m) => Account.fromJson({'gmfExempt': false, ...m}, serializer: s),
      );
      await restore(
        _db.financialParameters,
        (m) => FinancialParameter.fromJson(m, serializer: s),
      );
      await restore(
        _db.userSettings,
        (m) => UserSetting.fromJson(m, serializer: s),
      );
      await restore(_db.credits, (m) => Credit.fromJson(m, serializer: s));
      await restore(
        _db.informalDebts,
        (m) => InformalDebt.fromJson(m, serializer: s),
      );
      await restore(
        _db.informalDebtEntries,
        (m) => InformalDebtEntry.fromJson(m, serializer: s),
      );
      await restore(_db.budgets, (m) => Budget.fromJson(m, serializer: s));
      await restore(
        _db.recurringRules,
        (m) => RecurringRule.fromJson(m, serializer: s),
      );
      await restore(_db.goals, (m) => Goal.fromJson(m, serializer: s));
      await restore(
        _db.installmentPurchases,
        (m) => InstallmentPurchase.fromJson(m, serializer: s),
      );
      // Un respaldo v13–v16 (la era que enumeraba tablas a mano) exporta las
      // transacciones con `installmentPurchaseId` pero SIN la sección
      // `installment_purchases`: esa referencia colgante reventaba el commit
      // por FK y un respaldo legítimo quedaba inservible para siempre con el
      // mensaje de "archivo dañado" (auditoría final M10). Se sanea espejando
      // la semántica del FK (ON DELETE SET NULL): la cuota queda como gasto
      // categorizado normal — no se pierde nada real, el plan nunca estuvo en
      // el archivo.
      final planIds = <Object?>{
        for (final r in rows('installment_purchases')) r['id'],
      };
      await restore(_db.transactions, (m) {
        final ref = m['installmentPurchaseId'];
        final sane = (ref != null && !planIds.contains(ref))
            ? <String, dynamic>{...m, 'installmentPurchaseId': null}
            : m;
        return Transaction.fromJson(sane, serializer: s);
      });
      await restore(
        _db.netWorthSnapshots,
        (m) => NetWorthSnapshot.fromJson(m, serializer: s),
      );
      await restore(
        _db.creditPayments,
        (m) => CreditPayment.fromJson(m, serializer: s),
      );

      // Un respaldo v12–v15 no trae la categoría "Comisiones y cargos" ni la
      // tasa del 4×1000 (los seeds de beforeOpen solo corren con tablas
      // VACÍAS, y aquí acaban de llenarse): se re-siembran idempotentes, igual
      // que sus migraciones v15/v16 — sin esto la cuota de manejo caía "sin
      // clasificar" y el 4×1000 quedaba apagado en silencio (review F3, HIGH).
      final fee = kDefaultCategories.firstWhere(
        (c) => c.name == kFeeCategoryName,
      );
      final feeRows = await _db
          .customSelect(
            'SELECT id FROM categories WHERE name = ? AND kind = ?',
            variables: [Variable(fee.name), Variable(fee.kind.name)],
          )
          .get();
      if (feeRows.isEmpty) {
        await _db.customStatement(
          'INSERT INTO categories '
          '(name, kind, icon, color, bucket, is_default, archived, sort_order) '
          'VALUES (?, ?, ?, ?, ?, 1, 0, '
          '(SELECT COALESCE(MAX(sort_order), 0) + 1 FROM categories))',
          [fee.name, fee.kind.name, fee.icon, fee.color, fee.bucket?.name],
        );
      }
      final hasGmf = await _db
          .customSelect(
            "SELECT key FROM financial_parameters WHERE key = 'gmf.rate'",
          )
          .get();
      if (hasGmf.isEmpty) {
        await _db
            .into(_db.financialParameters)
            .insert(
              FinancialParametersCompanion.insert(
                key: 'gmf.rate',
                effectiveFrom: DateTime(2026, 1, 1),
                value: 0.004,
                label: const Value('4×1000 (GMF)'),
              ),
            );
      }
    });
    return RestoreSummary(counts);
  }
}
