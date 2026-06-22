import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path_provider/path_provider.dart';

import 'default_categories.dart';
import 'tables/accounts_table.dart';
import 'tables/budgets_table.dart';
import 'tables/categories_table.dart';
import 'tables/financial_parameters.dart';
import 'tables/transactions_table.dart';

// El generador de Drift crea este archivo (app_database.g.dart) a partir de las
// tablas declaradas. Contiene las clases de datos y los DAOs type-safe.
part 'app_database.g.dart';

/// Base de datos local de Guaca.
///
/// Es la **fuente de verdad local-first**: la app funciona 100% sin internet y
/// es instantánea. (Más adelante, en la Fase 7, sincronizaremos esto con el
/// PostgreSQL del servidor, pero el dato local siempre manda.)
@DriftDatabase(
  tables: [Accounts, Categories, Transactions, FinancialParameters, Budgets],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _open());

  /// Versión del esquema. Se incrementa cuando cambiamos tablas, y ahí se
  /// definen las migraciones para no perder los datos del usuario.
  @override
  int get schemaVersion => 4;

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
        },
        // Se ejecuta en cada apertura, después de crear/migrar.
        beforeOpen: (details) async {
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
                    isDefault: const Value(true),
                    sortOrder: Value(order++),
                  ),
                );
              }
            });
          }
        },
      );

  /// Abre la base SQLite local. `drift_flutter` se encarga de empaquetar SQLite
  /// y de ubicar el archivo en el directorio de soporte de la app.
  static QueryExecutor _open() => driftDatabase(
        name: 'guaca',
        native: const DriftNativeOptions(
          databaseDirectory: getApplicationSupportDirectory,
        ),
      );
}
