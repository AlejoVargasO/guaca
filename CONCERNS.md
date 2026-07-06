# CONCERNS — GUACA

Fronteras conocidas, trampas y deuda. Revisa esto antes de tocar deudas, tarjetas, dinero agregado o
notificaciones.

## Frontera nº1: tarjeta-cuenta ↔ `Credit` (N36/N37) — ✅ RESUELTA (unificación)
La tarjeta de crédito vive **SOLO como `Credit`** (deuda con cupo); `Account(tarjetaCredito)` ya no
se crea (la migración v12 convirtió las heredadas). Invariantes del modelo unificado:
- **Comprar con tarjeta** = `expense` con lado `creditId` (sube `currentBalance`, cuenta en
  presupuestos/cubos). **Pagar la tarjeta** = `transfer` con `toCreditId` (baja banco y deuda).
  Un ingreso/gasto tiene **exactamente un lado** (cuenta o tarjeta) y **sin destino** (guard).
- **"Tu dinero" = activos − deudas** (incluye el pendiente de compras a cuotas). Patrimonio neto
  en el tiempo = `NetWorthSnapshots` (**foto** mensual; nunca reconstruir del historial).
- **NO auto-saldar** una tarjeta cuyo rotativo llega a 0 si tiene **compras a cuotas activas** o
  **cuota de manejo** (> 0): quedaría huérfano el plan / se cortaría el cobro en silencio. El
  saldado se **re-evalúa** cuando una de esas condiciones desaparece (última cuota MSI, quitar la
  cuota de manejo, editar el saldo) y se **reabre** si alguna vuelve — regla única en
  `_reevaluateCreditSettled` (auditoría final M7; sin esto la tarjeta quedaba atascada en activas).
- Toda mutación de dinero pasa por `TransactionRepository` (reversa exacta al editar/borrar);
  `_applyCreditDelta` **rechaza** (no capa, con `CreditOverpaymentException` que la UI traduce a
  copy útil) operaciones que dejen la deuda < 0. El invariante se valida sobre el **ESTADO FINAL**
  de la transacción de BD, no por paso intermedio: `updateTransaction` aplica el efecto **neto** por
  entidad — editar la nota de un gasto con tarjeta ya pagada es legal (auditoría final H1).

## Dinero y saldos
- `Credit.currentBalance` es la deuda como magnitud **positiva** (un gasto con tarjeta la sube; un
  pago la baja). Toda mutación de saldo/deuda DEBE pasar por `TransactionRepository`. No repliques
  esa lógica.
- Pagar a un **tercero** por transferencia es un **GASTO con categoría**, no un `transfer` (si no, queda
  invisible en reportes). Por eso existe `Transaction.recipientName` + el toggle "¿es cuenta mía?".
- **Desglose de pagos (`CreditPayments`, Oleada 2 s4)**: es una **FOTO** del momento del pago
  (`balanceBefore` + interés estimado). Al editar, **nunca** re-fotografiar con el saldo vivo:
  se conserva la base histórica (solo se re-parte si cambió el monto); un pago pre-v17 sigue sin
  foto (sin backfill: reconstruir sería inventar). El abono sin cuentas (`registerPayment`) no deja
  movimiento ni foto (limitación aceptada; el empty state de "Ver pagos" lo explica).
- **Costos ligados** (4×1000/comisión) y sus transferencias padre, y las **cuotas** de compras a
  cuotas: **SOLO LECTURA** en el editor genérico (editar dejaría el costo/plan incoherente); se
  eliminan (reversa exacta) y se recrean.
- **Respaldo JSON**: `buildJsonBackup` itera `_db.allTables` — NO volver a enumerar tablas a mano
  (así se perdieron 5 tablas hasta la Oleada 2; hay un test que compara contra `allTables`).

## Fechas / recurrencias
- **Fin de mes:** `DateTime(2026, 2, 31)` **desborda** a marzo en Dart. Topa siempre con
  `daysInMonth` / `clamp` (ver `recurrence_schedule.dart`). Aplica a `dayOfMonth` de recurrencias, a
  `Credit.paymentDueDay` (día del mes 1–31, NO una fecha: deriva la fecha en Dart, no en SQL) y a la
  fecha estimada de cuotas MSI (`installment_plan.nextDueDate`).
- `nextDueDate` se guarda a **medianoche**; compara contra "hoy" truncado a medianoche.
- Auto-registro de recurrencias: el motor SÍ hace **catch-up** (una ocurrencia por periodo perdido,
  cada una fechada en su vencimiento). La garantía anti-duplicado (auditoría final H0): el catch-up
  de cada regla y su avance commitean **juntos en UNA transacción**, y el barrido está **serializado**
  (`_inFlight`, como la cuota de manejo) — boot/resume solapados comparten una sola pasada. La
  confirmación manual (`registerOnce`) avanza la regla ANTES de crear, con **concurrencia optimista**
  (`markExecuted` devuelve 0 filas si otra confirmación ganó → no se crea el movimiento). No hay
  `ruleId` en `Transaction` aún.
- **Editar una regla preserva su calendario vivo** si no se tocó fecha/frecuencia/día (H4): re-fechar
  `nextDueDate` al `startDate` re-materializaba TODAS las ocurrencias pasadas. `updateRule` además
  clampa el vencimiento después de `lastExecutedDate` para cualquier caller ingenuo.
- **Cuentas archivadas**: sus reglas quedan fuera de TODAS las superficies (pendientes/previsión del
  Inicio, recordatorios, `dueAsOf`) vía el join de `watchActiveRules`, no solo del motor; la pantalla
  de gestión las marca "(cuenta archivada)" y `registerOnce` las rechaza sin quemar la ocurrencia (M8).

## Notificaciones
- `zonedSchedule` **exige fecha futura** (lanza si es pasada): el scheduler solo agenda fechas futuras;
  los vencimientos ya pasados los cubre la tarjeta "pendientes" del Inicio.
- `tz.setLocalLocation('America/Bogota')` debe correr **antes** de cualquier `scheduleReminder`.
- El **dedupe de `BudgetAlertService` es en memoria** (`Set`, se pierde al reiniciar). Los recordatorios
  programados se reagendan desde cero con `cancelAllPending()` (= `cancelAllPendingNotifications`, **solo
  los pendientes**) + reprogramar con ids estables → idempotente. **No** uses `cancelAll()` del plugin:
  borra también las notificaciones **ya mostradas/en bandeja** (un recordatorio que ya sonó, una alerta
  de presupuesto sin leer).
- Cada `scheduleReminder` en `refreshSchedule` va en su propio `try/catch`: un fallo (carrera de la hora,
  OEM) no debe abortar el resto de la programación de la sesión.
- Recordatorios con **alarma inexacta** (`inexactAllowWhileIdle`): a propósito, para no pedir el permiso
  de alarma exacta de Android 12+ (mejor para la revisión de Play). Toleran ± minutos.
- **Con el bloqueo de app activo, los avisos NO llevan montos** (solo nivel y porcentaje): la bandeja
  es legible sin pasar el gate (auditoría final L26). En la duda (consulta fallida), se redacta.
- El gancho `onExpenseCreated`/`onExpenseRecorded` está cableado en TODAS las vías que crean gastos:
  entry sheet (incl. costos ligados de una transferencia, al crear y al borrar), motor de
  recurrencias, cuota de manejo y cuotas MSI (auditoría final M11). Si añades otra vía, conéctala.
- Filosofía: **pocas alertas valiosas > muchas ruidosas**; informar, no juzgar (sin "grading").

## Build / tooling
- El `.g.dart` (Drift) y `.freezed.dart` se **commitean** y se generan **en local** (no en CI). Si subes
  `schemaVersion`/cambias una tabla y olvidas `build_runner`, la app no compila o migra con un esquema
  viejo.
- **No** `dart format` sobre carpetas existentes (churn del diff).
- En **tests**, las notificaciones se mockean con un noop (un `show`/`zonedSchedule` real lanza
  `MissingPluginException`); abrir el `AppDatabase` real falla por `path_provider` → usa
  `NativeDatabase.memory()` o overridea `databaseProvider` / los providers que tocan la DB.
- El `ListView` del Inicio lleva `cacheExtent: 3000` (todas sus tarjetas se montan siempre): lo
  exigen el tour Completo (los pasos de tarjetas bajo el fold se omitían en pantallas cortas —
  auditoría final L25) y de paso los widget tests con viewport corto. No lo quites.
- **NUNCA correr `flutter build appbundle --release` y `flutter drive` (o cualquier build debug) a la
  vez**: cada build regenera `GeneratedPluginRegistrant.java` para SU modo, y el debug mete el plugin
  de `integration_test` (dev_dependency que no existe en release) → el release revienta con "package
  dev.flutter.plugins.integration_test does not exist". En serie: E2E primero, AAB de último. (Y la
  doble carga de Gradle deja al emulador sin CPU: ANR del System UI.)
- En Riverpod 3 el tipo `Override` (para tiparlo en firmas) vive en `flutter_riverpod/misc.dart`; el
  paquete principal no lo re-exporta.
- **`tutorial_coach_mark` tiene tres trampas** (bug del primer tester real): el globo crece SIN
  límite hacia su `align` (se sale de pantalla sin overflow visible), el tap en el velo solo
  funciona con `enableOverlayTab: true` POR target (el callback `onClickOverlay` solo no hace nada),
  y NO scrollea el objetivo a la vista. Por eso el tour corre como mini-tours secuenciales
  (`welcome_tutorial.dart`): `ensureVisible` antes de cada paso, lado del globo por espacio MEDIDO y
  altura acotada con cuerpo scrolleable. `integration_test/tour_test.dart` verifica botón-en-pantalla
  en cada paso; correrlo también con `adb shell wm size 1080x1920` (teléfonos cortos).

## Entorno
- Emulador `Pixel_8` a **4 GB RAM** (con 2 GB el Low Memory Killer mataba la app en la pestaña Deudas).
- Sembrar demo: test `flutter test` que escribe un `.sqlite` con ruta absoluta + `adb push`/`run-as cp`
  a `files/guaca.sqlite` (app parada, borrando `-wal`/`-shm`). Capturas: `adb exec-out screencap -p`
  vía **Bash** (PowerShell `>` corrompe el PNG por UTF-16).

## Restaurar respaldo y bloqueo de app (pulido F3 + auditoría final)
- `restoreJsonBackup` REEMPLAZA todo en una transacción; `inspectBackup` valida ANTES del diálogo.
  **Rechaza pre-v12** (cuentas-tarjeta con signo viejo = N1 de vuelta); v12–v15 reciben re-siembra
  idempotente de "Comisiones y cargos" y `gmf.rate`. Un respaldo v13–v16 con cuotas MSI (esa era no
  exportaba `installment_purchases`) restaura saneando la referencia colgante a NULL — la cuota queda
  como gasto normal (M10). Errores al usuario SIEMPRE vía `RestoreException` (español); lo demás cae
  al copy genérico. `buildJsonBackup`/`buildTransactionsCsv` leen TODO en **una transacción** (foto
  atómica: un barrido concurrente no puede colar un saldo sin su movimiento — L21).
- **`BackupService.restoreInFlight`**: los barridos (recurrencias/cuota de manejo, en boot y resume)
  DEBEN consultarlo — el picker manda la app a segundo plano y el resume barrería el mundo viejo
  sobre los datos restaurados. El flujo de restaurar re-barre al terminar.
- `AppLockGate` vive en el `builder` del MaterialApp (cubre todas las rutas) y **TAPA sin
  desmontar**: el contenido queda montado bajo la cortina (Stack + ExcludeFocus/Semantics). NO
  volver al swap child↔pantalla: destruía el Navigator (rutas imperativas, formularios) y el flujo
  de restaurar —cuyo picker pasa por segundo plano— abortaba en silencio (auditoría final H6).
- Activar en caliente NO re-bloquea (la sesión ya se autenticó). El auto-apagado del ajuste solo
  dispara con un `false` REAL de `isDeviceSupported` (el equipo perdió huella+PIN), avisando con
  SnackBar; si la CONSULTA falla (`null`), fail-closed: sigue bloqueada y se reintenta (M15).
  Limitación aceptada: la miniatura de Recientes muestra el último frame (FLAG_SECURE diferido:
  rompería las capturas del usuario).
- Los tests de widgets NO deben tocar BD real (fake-async se cuelga): override de
  `appLockEnabledProvider`/`settingsRepositoryProvider` con dobles.

## Release (Android)
- **`android:allowBackup="false"` + `dataExtractionRules`** (nube y device-to-device deshabilitados):
  sin esto, Android Auto Backup subía `guaca.sqlite` a Google Drive por defecto, contradiciendo la
  promesa "tus datos no salen del teléfono" de la ficha y la política de privacidad, y restauraba
  una BD vieja al reinstalar (auditoría final H5). NO reactivarlo sin actualizar `privacidad.html` y
  la ficha. El respaldo JSON manual de Ajustes es EL camino de migración.
- Pendiente hermano en iOS (antes del build de Codemagic): Application Support se respalda a iCloud
  por defecto — excluir la BD (`isExcludedFromBackup`) o actualizar la política.
- La migración v11→v12 calcula `newColumns` contra el **esquema físico** (`PRAGMA table_info`): el
  `alterTable` recrea con el esquema COMPILADO y listar columnas a mano rompía la actualización
  desde v3–v11 ("no such column" — auditoría final H2). Los tests de migración rebajan con
  `downgradeToV11` (forma física REAL de una v11); si añades columnas a `transactions` en v18+,
  añádelas también ahí.
- **Permiso INTERNET: existe SOLO para la actualización opcional de la usura** (`rates_update_service`,
  opt-in en Ajustes apagado por defecto — la política §9 lo exige; máx. 1 consulta/día; dataset
  público TIBC `pare-7x5i` de la SFC en datos.gov.co; usura = TIBC × 1,5; rango sano 3–60% para que
  un dato corrupto del portal no pise las tasas). Es lectura de datos públicos SIN datos del usuario:
  Data Safety sigue "No se recopilan datos" y `privacidad.html` §1 lo divulga. La UVT queda manual
  (cambia 1 vez/año, DIAN, sin dataset). Cualquier OTRA función con red debe repetir este patrón:
  opt-in + política ANTES + fallo silencioso.
- **Aviso de actualización = Play in-app updates (`in_app_update`)**: al abrir, si Play tiene
  versión nueva, Google muestra SU flujo inmediato a pantalla completa. Es Play Services (el mismo
  que auto-actualiza apps): no cambia Data Safety ni la política. Solo funciona instalada desde
  Play; en debug/emulador/sideload la consulta falla y se ignora (no es testeable en unit tests).
- **Crash reporting: decisión consciente de CERO SDKs de terceros** (Sentry/Crashlytics romperían
  "No se recopilan datos"). La visibilidad viene de dos fuentes: (1) **Android vitals** (crashes
  nativos, gratis, lo recolecta Play — no la app) y (2) el **informe de diagnóstico LOCAL**
  (`lib/core/diagnostics/`): los errores de Dart que NO tumban el proceso (build roto, provider
  fallido — invisibles para vitals) se persisten redactados (cifras tachadas, stack intacto) y el
  usuario los envía A MANO desde Ajustes → Ayuda (mismo principio que el respaldo JSON: la app no
  transmite nada sola). Hooks en `main.dart` + `DiagnosticProviderObserver` (Riverpod). Si algún
  día se agrega un SDK de crash: actualizar Data Safety, `privacidad.html` y la ficha ANTES.

## Suscripciones y alerta de gustos (Oleada 2 s5)
- La heurística exige **~1 cobro/mes** (un pago semanal/quincenal NO es suscripción: su "~$X/mes"
  mentiría) y **excluye categorías `need`** (arriendo/pensión no son "¿todavía la usas?").
- El descarte va por **clave normalizada** (minúsculas, sin acentos) en `UserSettings` JSON, con
  transacción (RMW atómico) y `undismissSubscription` (el "Deshacer" del SnackBar).
- La alerta de gustos usa el **mismo denominador que la BucketsCard**: mes en curso → ingreso
  estable; mes pasado → ingreso REAL del mes (`incomeFor`). Si cambias una de las dos reglas,
  cambia la otra (lección N9/N14: alerta y pantalla no pueden contradecirse).
- `bucketSpentFor` solo suma `expense`: NO sirve para el cubo `save` (la pantalla suma también
  transferencias a ahorro).
- Los gastos del **motor de recurrencias** disparan los avisos vía el gancho `onExpenseCreated`
  (cableado en `recurringEngineServiceProvider`); si añades otra vía de creación de gastos,
  conéctala también.

## Cosméticos / menores conocidos
- Tarjetas con mínimo %-del-saldo y piso 0: el saldo cae a 0 por redondeo ("no se acaba" visual).
- Parpadeo transitorio de barras en 0 mientras cargan los streams (se autocorrige).
- "Tu dinero" puede pintar un parcial inflado un instante en frío mientras cargan los streams
  (el snapshot de patrimonio sí espera; diferido de N36/N37 E4).
- Suscripciones: una **subida de precio >15%** oculta temporalmente al sospechoso (se re-basa al
  salir los cobros viejos de la ventana de 6 meses); `DateTime.now()` se captura al construir el
  provider (con Reportes abierto al cruzar de mes queda obsoleto hasta el próximo cambio de BD);
  la lista de descartes no se poda (crece poco: claves cortas).
