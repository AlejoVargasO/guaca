import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:path_provider/path_provider.dart';

import 'tables/accounts_table.dart';
import 'tables/financial_parameters.dart';

// El generador de Drift crea este archivo (app_database.g.dart) a partir de las
// tablas declaradas. Contiene las clases de datos y los DAOs type-safe.
part 'app_database.g.dart';

/// Base de datos local de Guaca.
///
/// Es la **fuente de verdad local-first**: la app funciona 100% sin internet y
/// es instantánea. (Más adelante, en la Fase 7, sincronizaremos esto con el
/// PostgreSQL del servidor, pero el dato local siempre manda.)
@DriftDatabase(tables: [Accounts, FinancialParameters])
class AppDatabase extends _$AppDatabase {
  AppDatabase([QueryExecutor? executor]) : super(executor ?? _open());

  /// Versión del esquema. Se incrementa cuando cambiamos tablas, y ahí se
  /// definen las migraciones para no perder los datos del usuario.
  @override
  int get schemaVersion => 2;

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
