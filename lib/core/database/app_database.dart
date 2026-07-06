import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path_provider/path_provider.dart';

import 'default_categories.dart';
import 'tables/accounts_table.dart';
import 'tables/budgets_table.dart';
import 'tables/categories_table.dart';
import 'tables/credit_payments_table.dart';
import 'tables/credits_table.dart';
import 'tables/goals_table.dart';
import 'tables/financial_parameters.dart';
import 'tables/informal_debts_table.dart';
import 'tables/installment_purchases_table.dart';
import 'tables/net_worth_snapshots_table.dart';
import 'tables/recurring_rules_table.dart';
import 'tables/transactions_table.dart';
import 'tables/user_settings_table.dart';

// El generador de Drift crea este archivo (app_database.g.dart) a partir de las
// tablas declaradas. Contiene las clases de datos y los DAOs type-safe.
part 'app_database.g.dart';

/// Base de datos local de Guaca.
///
/// Es la **fuente de verdad local-first**: la app funciona 100% sin internet y
/// es instantánea. (Más adelante, en la Fase 7, sincronizaremos esto con el
/// PostgreSQL del servidor, pero el dato local siempre manda.)
@DriftDatabase(
  tables: [
    Accounts,
    Categories,
    Transactions,
    FinancialParameters,
    Budgets,
    Credits,
    InformalDebts,
    InformalDebtEntries,
    UserSettings,
    RecurringRules,
    Goals,
    InstallmentPurchases,
    NetWorthSnapshots,
    CreditPayments,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _open());

  /// Versión del esquema. Se incrementa cuando cambiamos tablas, y ahí se
  /// definen las migraciones para no perder los datos del usuario.
  @override
  int get schemaVersion => 19;

  /// Cómo evoluciona el esquema sin perder los datos del usuario.
  @override
  MigrationStrategy get migration => MigrationStrategy(
    // Instalación nueva: crea todas las tablas.
    onCreate: (m) => m.createAll(),
    // Actualización de una versión a otra.
    onUpgrade: (m, from, to) async {
      // v1 → v2: se añadió la tabla de cuentas.
      if (from < 2) {
        await m.createTable(accounts);
      }
      // v2 → v3: categorías y transacciones.
      if (from < 3) {
        await m.createTable(categories);
        await m.createTable(transactions);
      }
      // v3 → v4: presupuestos mensuales por categoría (Fase 4).
      if (from < 4) {
        await m.createTable(budgets);
      }
      // v4 → v5: motor de deudas (Fase 5) — créditos formales e informales.
      if (from < 5) {
        await m.createTable(credits);
        await m.createTable(informalDebts);
        await m.createTable(informalDebtEntries);
      }
      // v5 → v6: ajustes del usuario (ingreso manual para el DTI — Fase 5c).
      if (from < 6) {
        await m.createTable(userSettings);
      }
      // v6 → v7: piso del pago mínimo y modalidad regulatoria del crédito
      // (auditoría: techo de usura correcto y mínimo % con piso real).
      // Idempotente: si se viene de una versión < 5, `credits` se acaba de
      // crear con el esquema actual (ya trae estas columnas), así que solo
      // las añade cuando faltan de verdad.
      if (from < 7) {
        await _addColumnIfMissing(
          m,
          credits,
          'min_payment_floor',
          credits.minPaymentFloor,
        );
        await _addColumnIfMissing(m, credits, 'modality', credits.modality);
      }
      // v7 → v8: transferencias entre cuentas (cuenta destino del movimiento).
      // Columna nullable sin default → SQLite permite ADD COLUMN con la
      // REFERENCES (las FKs están apagadas durante la migración). Idempotente.
      if (from < 8) {
        await _addColumnIfMissing(
          m,
          transactions,
          'to_account_id',
          transactions.toAccountId,
        );
      }
      // v8 → v9: motor de recurrencias (Oleada 1) + pago a un tercero.
      // `recurring_rules` es tabla nueva (createTable es seguro: una
      // instalación < v9 nunca la tiene). `recipient_name` es una columna
      // nullable sin default → ADD COLUMN idempotente como en v7→v8.
      if (from < 9) {
        await m.createTable(recurringRules);
        await _addColumnIfMissing(
          m,
          transactions,
          'recipient_name',
          transactions.recipientName,
        );
      }
      // v9 → v10: cubos 50/30/20 (Oleada 1). `bucket` es una columna nullable
      // sin default en `categories` → ADD COLUMN idempotente como en v7/v8/v9.
      if (from < 10) {
        await _addColumnIfMissing(m, categories, 'bucket', categories.bucket);
        // Backfill: a quien actualiza, dale a sus categorías por defecto el
        // mismo cubo sugerido que recibe una instalación nueva (el seed solo
        // corre con la tabla vacía). Sin esto, tras actualizar TODO el gasto
        // caería en "sin clasificar" y la feature nacería vacía. El guard
        // `bucket IS NULL` evita pisar lo que el usuario ya hubiera tocado.
        for (final c in kDefaultCategories) {
          final bucket = c.bucket;
          if (bucket == null) continue;
          await customStatement(
            'UPDATE categories SET bucket = ? '
            'WHERE is_default = 1 AND name = ? AND kind = ? AND bucket IS NULL',
            [bucket.name, c.name, c.kind.name],
          );
        }
      }
      // v10 → v11: metas de ahorro genéricas (sinking funds). Tabla nueva:
      // createTable es seguro (una instalación < v11 nunca la tiene).
      if (from < 11) {
        await m.createTable(goals);
      }
      // v11 → v12: unificación tarjeta-cuenta ↔ Credit (N36/N37, Etapa 2).
      // `transactions.accountId` pasa a NULLABLE (un gasto con tarjeta no
      // tiene cuenta) y se añaden `credit_id`/`to_credit_id` (FK nullable a
      // Credits). SQLite NO permite quitar el NOT NULL de una columna con
      // ALTER, así que recreamos la tabla con `alterTable(TableMigration)`:
      // copia los datos 1:1 por nombre (accountId se preserva).
      //
      // OJO: `alterTable` recrea la tabla con el esquema COMPILADO (v17) y
      // copia por nombre TODA columna que no esté en `newColumns` — también
      // las de pasos POSTERIORES (installment_purchase_id de v13; medio y
      // linked_transaction_id de v16), que en una BD real v3–v11 no existen
      // todavía. Listarlas a mano dejaba el "INSERT ... SELECT" leyendo
      // columnas inexistentes y la migración entera reventaba con "no such
      // column" (auditoría final H2). Por eso `newColumns` se calcula
      // dinámicamente contra el esquema FÍSICO (PRAGMA table_info): toda
      // columna compilada que la tabla vieja no tenga nace NULL (todas son
      // nullable) y los pasos posteriores, idempotentes, la ven presente y
      // se saltan. A prueba de futuro si v18+ añade otra columna. Las FKs
      // están apagadas durante la migración.
      if (from < 12) {
        final physicalInfo = await customSelect(
          'PRAGMA table_info(transactions)',
        ).get();
        final physical = {
          for (final row in physicalInfo) row.read<String>('name'),
        };
        await m.alterTable(
          TableMigration(
            transactions,
            newColumns: [
              for (final c in transactions.$columns)
                if (!physical.contains(c.$name)) c,
            ],
          ),
        );
        // 2b: migrar cada cuenta tipo tarjetaCredito a un `Credit` (tarjeta) y
        // reasignar sus movimientos, para que la tarjeta viva SOLO como deuda
        // con cupo (N36/N37). Best-effort: sin usuarios en producción, el
        // usuario completa tasa/cupo/fechas después. Las FKs están apagadas
        // aquí, así que los SetNull/RESTRICT no disparan y los aplicamos a
        // mano (recurring_rules, goals).
        final cardAccounts = await customSelect(
          "SELECT id, name, institution_code, balance FROM accounts "
          "WHERE type = 'tarjetaCredito'",
        ).get();
        for (final row in cardAccounts) {
          final accId = row.read<int>('id');
          final name = row.read<String>('name');
          final institutionCode = row.read<String?>('institution_code');
          final balance = row.read<int>('balance'); // deuda (magnitud +)
          final debt = balance < 0 ? 0 : balance; // saldo a favor → sin deuda
          // Crea la tarjeta-Credit. Tasa por defecto (usura de consumo
          // vigente); cupo, fechas y mínimo quedan NULL para completar.
          final creditId = await into(credits).insert(
            CreditsCompanion.insert(
              type: CreditType.creditCard,
              name: name,
              institutionCode: Value(institutionCode),
              currentBalance: debt,
              tasaEa: 0.2879, // usura consumo jun 2026; ajustable en "Editar"
              isPaid: Value(debt == 0),
              settledAt: debt == 0
                  ? Value(DateTime.now())
                  : const Value.absent(),
            ),
          );
          // Reasigna sus movimientos sin perder historial: los que la cargaban
          // (account_id) pasan a credit_id; los pagos a ella (to_account_id) a
          // to_credit_id. (Un transfer raro con la tarjeta como ORIGEN queda
          // con credit_id de origen —un avance de efectivo— que el modelo aún
          // no recalcula, pero se conserva.)
          await customStatement(
            'UPDATE transactions SET credit_id = ?, account_id = NULL '
            'WHERE account_id = ?',
            [creditId, accId],
          );
          await customStatement(
            'UPDATE transactions SET to_credit_id = ?, to_account_id = NULL '
            'WHERE to_account_id = ?',
            [creditId, accId],
          );
          // Las reglas recurrentes (FK NOT NULL a la cuenta) no soportan
          // tarjeta: se borran (el usuario las recrea como gasto recurrente
          // desde una cuenta).
          await customStatement(
            'DELETE FROM recurring_rules WHERE account_id = ?',
            [accId],
          );
          // Las metas ligadas a la cuenta-tarjeta pierden el vínculo (como el
          // SetNull del FK, que con las FKs apagadas no dispara solo).
          await customStatement(
            'UPDATE goals SET account_id = NULL WHERE account_id = ?',
            [accId],
          );
          await customStatement('DELETE FROM accounts WHERE id = ?', [accId]);
        }
      }
      // v12 → v13: compras a cuotas / MSI (N36/N37 Etapa 3, Modelo C).
      // `installment_purchases` es tabla nueva (createTable es seguro: una
      // instalación < v13 nunca la tiene). `installment_purchase_id` es una
      // columna nullable sin default en `transactions` → ADD COLUMN
      // idempotente, como to_account_id/recipient_name/bucket (no hace falta
      // recrear la tabla, a diferencia de v11→v12). Las FKs están apagadas
      // durante la migración.
      if (from < 13) {
        await m.createTable(installmentPurchases);
        await _addColumnIfMissing(
          m,
          transactions,
          'installment_purchase_id',
          transactions.installmentPurchaseId,
        );
      }
      // v13 → v14: patrimonio neto en el tiempo (N36/N37 Etapa 4). Tabla nueva:
      // createTable es seguro (una instalación < v14 nunca la tiene).
      if (from < 14) {
        await m.createTable(netWorthSnapshots);
      }
      // v14 → v15: cuota de manejo de la tarjeta (Oleada 2, costos reales).
      // Dos columnas nullable en `credits` → ADD COLUMN idempotente. Y se
      // siembra la categoría "Comisiones y cargos" para quien actualiza (el
      // seed solo corre con la tabla vacía); idempotente por nombre+kind,
      // mismo estilo raw-SQL del backfill de cubos (v10).
      if (from < 15) {
        await _addColumnIfMissing(
          m,
          credits,
          'cuota_manejo',
          credits.cuotaManejo,
        );
        await _addColumnIfMissing(
          m,
          credits,
          'cuota_manejo_next_charge',
          credits.cuotaManejoNextCharge,
        );
        final fee = kDefaultCategories.firstWhere(
          (c) => c.name == kFeeCategoryName,
        );
        final feeRows = await customSelect(
          'SELECT id FROM categories WHERE name = ? AND kind = ?',
          variables: [Variable(fee.name), Variable(fee.kind.name)],
        ).get();
        // Solo si ya hay categorías de una versión anterior. En una
        // instalación nueva (o un upgrade desde antes de v3) la tabla está
        // vacía aquí y `beforeOpen` siembra TODO el catálogo al abrir —incluida
        // ésta—; insertarla ahora dejaría la tabla "no vacía" y el seed se
        // saltaría el resto.
        final anyCats = await customSelect(
          'SELECT 1 FROM categories LIMIT 1',
        ).get();
        if (feeRows.isEmpty && anyCats.isNotEmpty) {
          await customStatement(
            'INSERT INTO categories '
            '(name, kind, icon, color, bucket, is_default, archived, sort_order) '
            'VALUES (?, ?, ?, ?, ?, 1, 0, '
            '(SELECT COALESCE(MAX(sort_order), 0) + 1 FROM categories))',
            [fee.name, fee.kind.name, fee.icon, fee.color, fee.bucket?.name],
          );
        }
      }
      // v15 → v16: comisiones y 4×1000 (Oleada 2). `gmf_exempt` en cuentas
      // (marca de exención del 4×1000), `medio` y `linked_transaction_id` en
      // movimientos (canal + costo ligado). Columnas idempotentes. Y se siembra
      // la tasa del 4×1000 (`gmf.rate`) para quien actualiza.
      if (from < 16) {
        await _addColumnIfMissing(
          m,
          accounts,
          'gmf_exempt',
          accounts.gmfExempt,
        );
        await _addColumnIfMissing(m, transactions, 'medio', transactions.medio);
        await _addColumnIfMissing(
          m,
          transactions,
          'linked_transaction_id',
          transactions.linkedTransactionId,
        );
        final hasGmf = await customSelect(
          "SELECT key FROM financial_parameters WHERE key = 'gmf.rate'",
        ).get();
        if (hasGmf.isNotEmpty) {
          // ya está
        } else {
          final anyParams = await customSelect(
            'SELECT 1 FROM financial_parameters LIMIT 1',
          ).get();
          if (anyParams.isNotEmpty) {
            await into(financialParameters).insert(
              FinancialParametersCompanion.insert(
                key: 'gmf.rate',
                effectiveFrom: DateTime(2026, 1, 1),
                value: 0.004, // 0,4% = 4×1000
                label: const Value('4×1000 (GMF)'),
              ),
            );
          }
        }
      }
      // v16 → v17: desglose capital/interés de los pagos a crédito (Oleada
      // 2, slice 4). Tabla nueva: createTable es seguro (una instalación
      // < v17 nunca la tiene). Sin backfill: el desglose es una FOTO del
      // saldo previo al pago, y ese saldo no se puede reconstruir honesto
      // para pagos viejos (ediciones manuales de saldo, saldos de
      // apertura); esos pagos quedan "sin desglose" en la UI.
      if (from < 17) {
        await m.createTable(creditPayments);
      }
      // v17 → v18: pagos fijos con cargo a TARJETA (hallazgo del 1er
      // tester: servicios/suscripciones se cobran automático a la
      // tarjeta). `account_id` pasa a nullable y entra `credit_id` —
      // SQLite no relaja NOT NULL con ADD COLUMN, así que se recrea con
      // alterTable. Columnas nuevas contra el esquema FÍSICO (lección
      // v12/H2): si la tabla nació en una versión que ya la creó con la
      // forma compilada, no hay nada que añadir.
      if (from < 18) {
        final physicalInfo = await customSelect(
          'PRAGMA table_info(recurring_rules)',
        ).get();
        final physical = {
          for (final row in physicalInfo) row.read<String>('name'),
        };
        await m.alterTable(
          TableMigration(
            recurringRules,
            newColumns: [
              for (final c in recurringRules.$columns)
                if (!physical.contains(c.$name)) c,
            ],
          ),
        );
      }
      // v18 → v19: rentabilidad de cuentas (Nu, CDTs). Columna nullable
      // idempotente; el tipo nuevo `cdt` no necesita migración (textEnum
      // guarda el nombre del enum).
      if (from < 19) {
        await _addColumnIfMissing(
          m,
          accounts,
          'interest_rate_ea',
          accounts.interestRateEa,
        );
      }
    },
    // Se ejecuta en cada apertura, después de crear/migrar.
    beforeOpen: (details) async {
      // Activa la integridad referencial en runtime. Al proveer un beforeOpen
      // propio se pierde la activación por defecto de Drift, dejando el
      // onDelete:cascade declarado como código muerto y sin red de seguridad
      // contra huérfanos (hallazgo N18). Va aquí (tras migrar) porque durante
      // la migración conviene tenerla apagada.
      await customStatement('PRAGMA foreign_keys = ON');

      // Sembrar las categorías por defecto si la tabla está vacía
      // (idempotente: no duplica en arranques posteriores).
      final existing = await select(categories).get();
      if (existing.isEmpty) {
        await batch((b) {
          var order = 0;
          for (final c in kDefaultCategories) {
            b.insert(
              categories,
              CategoriesCompanion.insert(
                name: c.name,
                kind: c.kind,
                icon: c.icon,
                color: c.color,
                bucket: Value(c.bucket),
                isDefault: const Value(true),
                sortOrder: Value(order++),
              ),
            );
          }
        });
      }

      // Sembrar parámetros financieros base si la tabla está vacía
      // (idempotente). Son el "piso" para que el motor de deudas funcione sin
      // internet desde el primer arranque; luego el servidor (Fase 7) empuja
      // los valores mensuales. Valores vigentes junio 2026 (informe §2/§3).
      final paramsExisting = await select(financialParameters).get();
      if (paramsExisting.isEmpty) {
        final usuraVigencia = DateTime(2026, 6, 1);
        await batch((b) {
          b.insertAll(financialParameters, [
            FinancialParametersCompanion.insert(
              key: 'usura.consumo',
              effectiveFrom: usuraVigencia,
              value: 0.2879, // 28,79% E.A.
              label: const Value('Usura consumo y ordinario (jun 2026)'),
            ),
            FinancialParametersCompanion.insert(
              key: 'usura.bajo_monto',
              effectiveFrom: usuraVigencia,
              value: 0.4140, // 41,40% E.A.
              label: const Value('Usura crédito de bajo monto (jun 2026)'),
            ),
            FinancialParametersCompanion.insert(
              key: 'uvt',
              effectiveFrom: DateTime(2026, 1, 1), // la UVT rige por año
              value: 52374, // pesos
              label: const Value('UVT 2026'),
            ),
            FinancialParametersCompanion.insert(
              key: 'gmf.rate',
              effectiveFrom: DateTime(2026, 1, 1),
              value: 0.004, // 0,4% = 4×1000 (GMF)
              label: const Value('4×1000 (GMF)'),
            ),
          ]);
        });
      }
    },
  );

  /// Añade [column] a [table] solo si aún no existe (consulta el esquema real con
  /// PRAGMA table_info). Hace la migración por `addColumn` idempotente y robusta.
  Future<void> _addColumnIfMissing(
    Migrator m,
    TableInfo table,
    String columnName,
    GeneratedColumn<Object> column,
  ) async {
    final info = await customSelect(
      'PRAGMA table_info(${table.actualTableName})',
    ).get();
    final exists = info.any((row) => row.data['name'] == columnName);
    if (!exists) await m.addColumn(table, column);
  }

  /// Abre la base SQLite local. `drift_flutter` se encarga de empaquetar SQLite
  /// y de ubicar el archivo en el directorio de soporte de la app.
  static QueryExecutor _open() => driftDatabase(
    name: 'guaca',
    native: const DriftNativeOptions(
      databaseDirectory: getApplicationSupportDirectory,
    ),
  );
}
