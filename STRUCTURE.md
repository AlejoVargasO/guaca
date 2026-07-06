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
                             recurring_rules, goals, installment_purchases, net_worth_snapshots,
                             credit_payments)
    money/                   Money (value object entero) + money_input (formatter, validador)
    finance/                 Motor financiero PURO: rate_conversion, amortization
    notifications/           NotificationService (local notifs) + su provider
    navigation/              HomeShell (5 tabs) + HomeTab enum + homeTabProvider
    router/                  go_router (una ruta '/')
    theme/                   AppTheme, AppColors (con variantes por brillo)
    security/                Bloqueo de app (AppLockGate + local_auth, huella/PIN del sistema)
    diagnostics/             Informe de diagnóstico LOCAL (DiagnosticLog + observer de Riverpod):
                             errores técnicos redactados que el usuario envía a mano desde Ajustes
    tutorial/                Tour de bienvenida (welcome_tutorial, tutorial_keys)
    widgets/                 Widgets compartidos (FriendlyErrorView, LabeledFigure, ...)
  features/<feature>/
    data/                    Repositorios (acceso Drift) + *_view (DTOs de join) + servicios
    domain/                  Lógica pura testeable (sin Flutter ni Drift)
    presentation/            Providers Riverpod + pantallas + widgets/
```

## Features actuales
- `accounts` — cuentas (efectivo, banco, billetera, ahorro, **CDT/inversión**; la tarjeta de
  crédito vive en Deudas como `Credit` desde N36/N37) + marca de exención del 4×1000 (`gmfExempt`)
  + **rentabilidad opcional** (`interestRateEa`, v19): proyección informativa del rendimiento
  mensual (`domain/account_yield.dart`) — la app proyecta pero NUNCA acredita plata sola; el
  rendimiento real lo consigna el banco y el usuario lo anota como ingreso. El tipo `cdt` no
  cuenta como cuenta de ahorro para el fondo de emergencia (plata no líquida).
- `transactions` — ingresos, gastos (también **con tarjeta**: lado `creditId`) y
  **transferencias/pagos de tarjeta** (`toAccountId`/`toCreditId`); `TransactionRepository`
  (saldos atómicos, reversa exacta, costos ligados 4×1000/comisión, foto del desglose de pagos).
- `dashboard` — pantalla Inicio (número héroe "Tu dinero" = activos − deudas + tarjetas-resumen)
  y el **onboarding guiado "Primeros pasos"** (`first_steps_card.dart`): checklist de 3 acciones
  con datos REALES (cuenta, movimiento, presupuesto) cuyos checks se derivan de la BD viva; al
  completarse o descartarse se despide para siempre (`onboarding.firstSteps.dismissed`).
- `budgets` — presupuesto mensual por categoría, semáforo 60/85, alerta por notificación +
  **alerta agregada de gustos** (total del cubo `want` vs. tope sugerido del preset; Oleada 2).
- `debts` — créditos formales (`Credit`, la tarjeta vive aquí) e informales (`InformalDebt`);
  DTI, plan de salida, trampa del pago mínimo, usura/UVT (`financial_parameters`), **compras a
  cuotas/MSI** (`InstallmentPurchases`), **cuota de manejo** con cobro automático y **desglose
  capital/interés de cada pago** (`CreditPayments` + pantalla "Ver pagos"; Oleada 2).
- `reports` — patrimonio neto en el tiempo (`NetWorthSnapshots`), torta de gastos, barras de
  flujo, burndown de deuda, tasas de referencia, **cubos 50/30/20** (`computeBucketReport`) y
  **posibles suscripciones** (heurística pura `subscription_detector` + tarjeta descartable;
  Oleada 2).
- `categories` — gestión de categorías (kind ingreso/gasto, archivado, **cubo 50/30/20** vía la
  columna `bucket`).
- `settings` — ingreso manual, tasas editables, export CSV/JSON, repetir tutorial, **preset 50/30/20
  ↔ 70/20/10**, config del fondo de emergencia (en `UserSettings`), el **informe de diagnóstico**
  (ver/enviar/borrar los errores técnicos registrados por `core/diagnostics`) y la **actualización
  opcional de la usura por internet** (`rates_update_service`: dataset TIBC de la SFC en
  datos.gov.co, opt-in apagado por defecto, 1 consulta/día).
- `recurring` — **motor de recurrencias** (`RecurringRule`), recordatorios programados y
  el resumen "Pagos fijos" del Inicio. (Oleada 1.) Desde v18 la fuente puede ser una cuenta
  **o una tarjeta** (`creditId` — suscripciones/servicios con cargo automático a la tarjeta;
  el gasto materializado sube su deuda).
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

## Marca y tiendas
```
tool/generate_brand_assets_test.dart   Genera el arte (ícono/splash/listing) con Canvas
assets/icon/                            PNGs de marca (fuente de launcher_icons/native_splash)
store/play/                             Ficha de Play: LISTING.md, icon 512, feature graphic, screenshots/
store/web/                              Sitio publicable (GitHub Pages): landing + privacidad.html
docs/RELEASE.md                         Guía operativa de publicación (Play + App Store)
android/key.properties + upload-keystore.jks   Firma de release (GITIGNORED — respaldar)
```
