# STRUCTURE — GUACA

Organización **feature-first**: lo transversal vive en `lib/core/`, y cada dominio funcional en
`lib/features/<feature>/` con capas `data` / `domain` / `presentation`.

```
lib/
  main.dart                  Arranque: ProviderScope, MaterialApp.router, init de timezone,
                             permiso de notificaciones y corrida del motor de recurrencias.
  core/                      Transversal (no pertenece a una sola feature)
    database/                Drift: AppDatabase, databaseProvider, migraciones
      app_database.dart      @DriftDatabase, schemaVersion, MigrationStrategy, seed (beforeOpen)
      app_database.g.dart    GENERADO (build_runner) — no editar a mano, sí commitear
      database_provider.dart Provider<AppDatabase> único (singleton de la app)
      tables/                Una clase Table por archivo (accounts, categories, transactions,
                             budgets, credits, informal_debts, user_settings, financial_parameters,
                             recurring_rules, goals)
    money/                   Money (value object entero) + money_input (formatter, validador)
    finance/                 Motor financiero PURO: rate_conversion, amortization
    notifications/           NotificationService (local notifs) + su provider
    navigation/              HomeShell (5 tabs) + HomeTab enum + homeTabProvider
    router/                  go_router (una ruta '/')
    theme/                   AppTheme, AppColors (con variantes por brillo)
    tutorial/                Tour de bienvenida (welcome_tutorial, tutorial_keys)
    widgets/                 Widgets compartidos (FriendlyErrorView, LabeledFigure, ...)
  features/<feature>/
    data/                    Repositorios (acceso Drift) + *_view (DTOs de join) + servicios
    domain/                  Lógica pura testeable (sin Flutter ni Drift)
    presentation/            Providers Riverpod + pantallas + widgets/
```

## Features actuales
- `accounts` — cuentas (efectivo, banco, billetera, tarjeta de crédito, ahorro). `signedBalance`.
- `transactions` — ingresos, gastos y **transferencias**; `TransactionRepository` (saldos atómicos).
- `dashboard` — pantalla Inicio (número héroe + tarjetas-resumen con "Ver").
- `budgets` — presupuesto mensual por categoría, semáforo 60/85, alerta por notificación.
- `debts` — créditos formales (`Credit`) e informales (`InformalDebt`); DTI, plan de salida,
  trampa del pago mínimo, usura/UVT (`financial_parameters`).
- `reports` — torta de gastos, barras de flujo, burndown de deuda, tasas de referencia y
  **cubos 50/30/20** (3 barras real vs. recomendado). Dominio `bucket_breakdown` (`computeBucketReport`).
- `categories` — gestión de categorías (kind ingreso/gasto, archivado, **cubo 50/30/20** vía la
  columna `bucket`).
- `settings` — ingreso manual, tasas editables, export CSV/JSON, repetir tutorial, **preset 50/30/20
  ↔ 70/20/10** y config del fondo de emergencia (en `UserSettings`).
- `recurring` — **motor de recurrencias** (`RecurringRule`), recordatorios programados y
  el resumen "Pagos fijos" del Inicio. (Oleada 1.)
- `emergency` — **fondo de emergencia autocalculado** (gastos de cubo "necesidad" × N meses;
  progreso contra una cuenta de ahorro): tarjeta de Inicio + pantalla de detalle/config. (Oleada 1.)
- `goals` — **metas de ahorro genéricas** (sinking funds): `Goal` (monto, fecha opc., cuenta de
  ahorro ligada) → aporte mensual sugerido; pantalla de metas + tarjeta de Inicio. (Oleada 1, Tema E.)

## Dónde está cada cosa
- **Una tabla nueva** → `lib/core/database/tables/<x>_table.dart` + registrarla en `app_database.dart`
  (`@DriftDatabase.tables`, subir `schemaVersion`, bloque `if (from < N)` en `onUpgrade`) + build_runner.
- **Acceso a datos** → `features/<x>/data/<x>_repository.dart` (toma `AppDatabase` por constructor).
- **Cálculo puro** (fechas, tasas, amortización) → `features/<x>/domain/` o `core/finance/`.
- **Estado / queries reactivas** → `features/<x>/presentation/<x>_providers.dart`.
- **Pantalla full-screen** → `features/<x>/presentation/<x>_screen.dart` (con `static open(context)`).
- **Formulario** → `features/<x>/presentation/widgets/<x>_form_sheet.dart` (bottom sheet).

## Tests
```
test/                    Espejo de lib/: test/core/..., test/features/<x>/...
integration_test/        E2E con el robot (drive-guaca)
```
