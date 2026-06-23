# ARCHITECTURE — GUACA

Principios y patrones que hacen que el código sea predecible. Lee esto antes de añadir una feature.

## 1. Local-first, una sola fuente de verdad
- La **base Drift local es la fuente de verdad**. La app funciona 100% offline y es instantánea.
- Hay **un único `AppDatabase`**, expuesto por `databaseProvider` (`core/database/database_provider.dart`)
  y cerrado con `ref.onDispose`. **Nunca** se instancia `AppDatabase` en otro sitio (salvo tests, que
  usan `NativeDatabase.memory()` o un archivo temporal).
- Backend/sync/IA son **Fase 7**: no existen aún. No metas red en el camino crítico.

## 2. Capas por feature (data / domain / presentation)
- **data** — repositorios planos: `class XRepository { final AppDatabase _db; XRepository(this._db); }`.
  Exponen `watchX()` (`Stream`, lectura reactiva → `query.watch().map(...)`) y métodos `Future`
  (lectura puntual `.get()/.getSingleOrNull()`, o escritura). Toda escritura que toque saldo o varias
  filas va envuelta en `_db.transaction(() async {...})` (atomicidad).
- **domain** — funciones/clases **puras y testeables**, sin Flutter ni Drift (cálculo de tasas,
  amortización, fechas de recurrencia, DTI, semáforos). Aquí está el valor diferenciador.
- **presentation** — providers Riverpod + UI. La UI **observa** providers; no llama repos para leer.

## 3. Riverpod (sin codegen)
- **Repo:** `final xRepositoryProvider = Provider((ref) => XRepository(ref.watch(databaseProvider)));`
  (singleton, sin `autoDispose`).
- **Lectura mensual:** `StreamProvider.autoDispose.family<List<T>, DateTime>` por mes — la family por
  `DateTime` hace que Dashboard y la pestaña compartan **una sola** suscripción Drift cuando miran el
  mismo mes.
- **"Hoy"/"este mes":** `Provider<DateTime>` truncado (`currentMonthProvider`, `todayProvider`) que el
  Dashboard **invalida al volver a foreground / cruzar fin de mes** (si no, "este mes" se queda pegado).
- **Derivados:** un `Provider` que combina varios `AsyncValue` con `.when(...)` y propaga loading/error.
- **Servicios con efecto** (notificaciones): clase con deps inyectadas, expuesta como `Provider` que
  hace `ref.watch` de repo + `notificationServiceProvider`.

## 4. Dinero y saldos
- **Todo el dinero es `int` de pesos** envuelto en `Money` (`core/money/`). Nunca `double` para dinero.
- **`TransactionRepository` es la ÚNICA ruta que ajusta saldos** (`_applyMovement`/`_applyDelta`,
  atómico). Una **tarjeta de crédito** guarda su deuda como magnitud positiva, así que el efecto se
  **invierte** (un gasto sube la deuda; un abono la baja). Cualquier feature que deba mover saldo
  (p. ej. el motor de recurrencias) **delega en este repo**, no inserta a mano.

## 5. Migraciones de esquema (Drift)
- `onUpgrade` es una **cascada de `if (from < N)`** (no else-if): una instalación vieja aplica todos los
  pasos en orden. Tabla nueva → `await m.createTable(x)`. Columna nueva → `_addColumnIfMissing(...)`
  (idempotente: consulta `PRAGMA table_info` antes de añadir).
- `beforeOpen` activa `PRAGMA foreign_keys = ON` (tras migrar) y **siembra** datos por defecto solo si
  la tabla está vacía (categorías, parámetros financieros).
- Subir `schemaVersion`, registrar la tabla en `@DriftDatabase.tables`, correr build_runner, **commitear
  el `.g.dart`** y añadir un test de migración (`test/core/database/migration_test.dart`).

## 6. Navegación
- `go_router` con **una sola ruta `/`** → `HomeShell`. `HomeShell` mantiene **5 pestañas** vivas con
  `IndexedStack` + `NavigationBar` (dos `switch` exhaustivos sobre `HomeTab`). **5 tabs es el tope.**
- Lo demás es **full-screen** vía `Navigator.push(MaterialPageRoute(...))` (patrón `static open(context)`,
  p. ej. `ReportsScreen`, `SettingsScreen`, `RecurringRulesScreen`) o **bottom sheets**
  (`showModalBottomSheet`, `static show(context)`), no rutas de go_router.
- Las tarjetas-resumen del Dashboard saltan de pestaña con `homeTabProvider.notifier.select(...)`;
  las que abren full-screen usan `push` (no `select`).

## 7. Notificaciones
- `NotificationService` (envoltorio fino) con dos canales: **`budget_alerts`** (`show` inmediato, lo
  dispara `BudgetAlertService` tras registrar un gasto) y **`payment_reminders`** (`zonedSchedule`
  programado, lo maneja `PaymentReminderService`). Hora local fijada a `America/Bogota`.
- Las notificaciones son **accesorias**: cada llamada va en `try/catch` para que un fallo del plugin
  nunca tumbe el flujo principal (registrar un movimiento, guardar una regla).

## 8. Ciclo de vida
- El único gancho de ciclo de vida vive en `DashboardScreen`: `AppLifecycleListener(onResume:)` +
  un `Timer` de rollover de fin de mes. En `onResume` se refresca "este mes", se invalida `todayProvider`
  y se corre el **motor de recurrencias** + reprogramación de recordatorios. El arranque (`main.dart`)
  hace lo mismo una vez tras el primer frame.

## 9. Errores
- Captura central en `main.dart` (`runZonedGuarded` + `FlutterError.onError`). En UI, los streams se
  pintan con `.when(loading/error/data)` y un `FriendlyErrorView` calmado; un estado vacío es válido.
