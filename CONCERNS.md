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
  **cuota de manejo** (> 0): quedaría huérfano el plan / se cortaría el cobro en silencio.
- Toda mutación de dinero pasa por `TransactionRepository` (reversa exacta al editar/borrar);
  `_applyCreditDelta` **rechaza** (no capa) pagos que dejen la deuda < 0.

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
  `daysInMonth` / `clamp` (ver `recurrence_schedule.dart`). Aplica a `dayOfMonth` de recurrencias y a
  `Credit.paymentDueDay` (día del mes 1–31, NO una fecha: deriva la fecha en Dart, no en SQL).
- `nextDueDate` se guarda a **medianoche**; compara contra "hoy" truncado a medianoche.
- Auto-registro de recurrencias: **no hay catch-up masivo** — al vencer se crea **una** ocurrencia y se
  salta al próximo vencimiento futuro. El avance de la regla ocurre **antes** de crear el movimiento
  (preferimos perder una ocurrencia rarísima a duplicar dinero; no hay `ruleId` en `Transaction` aún).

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
- Filosofía: **pocas alertas valiosas > muchas ruidosas**; informar, no juzgar (sin "grading").

## Build / tooling
- El `.g.dart` (Drift) y `.freezed.dart` se **commitean** y se generan **en local** (no en CI). Si subes
  `schemaVersion`/cambias una tabla y olvidas `build_runner`, la app no compila o migra con un esquema
  viejo.
- **No** `dart format` sobre carpetas existentes (churn del diff).
- En **tests**, las notificaciones se mockean con un noop (un `show`/`zonedSchedule` real lanza
  `MissingPluginException`); abrir el `AppDatabase` real falla por `path_provider` → usa
  `NativeDatabase.memory()` o overridea `databaseProvider` / los providers que tocan la DB.
- Widget tests del Dashboard: el `ListView` es perezoso; con muchas tarjetas, las de abajo
  ("Movimientos recientes") no se construyen en el alto por defecto (600px) → usa un viewport alto.

## Entorno
- Emulador `Pixel_8` a **4 GB RAM** (con 2 GB el Low Memory Killer mataba la app en la pestaña Deudas).
- Sembrar demo: test `flutter test` que escribe un `.sqlite` con ruta absoluta + `adb push`/`run-as cp`
  a `files/guaca.sqlite` (app parada, borrando `-wal`/`-shm`). Capturas: `adb exec-out screencap -p`
  vía **Bash** (PowerShell `>` corrompe el PNG por UTF-16).

## Restaurar respaldo y bloqueo de app (pulido F3)
- `restoreJsonBackup` REEMPLAZA todo en una transacción; `inspectBackup` valida ANTES del diálogo.
  **Rechaza pre-v12** (cuentas-tarjeta con signo viejo = N1 de vuelta); v12–v15 reciben re-siembra
  idempotente de "Comisiones y cargos" y `gmf.rate`. Errores al usuario SIEMPRE vía
  `RestoreException` (español); lo demás cae al copy genérico.
- **`BackupService.restoreInFlight`**: los barridos (recurrencias/cuota de manejo, en boot y resume)
  DEBEN consultarlo — el picker manda la app a segundo plano y el resume barrería el mundo viejo
  sobre los datos restaurados. El flujo de restaurar re-barre al terminar.
- `AppLockGate` vive en el `builder` del MaterialApp (cubre todas las rutas). Activar en caliente NO
  re-bloquea (la sesión ya se autenticó); si el equipo pierde huella+PIN se auto-apaga el ajuste (no
  dejar al dueño fuera de SUS datos). Limitación aceptada: la miniatura de Recientes muestra el
  último frame (FLAG_SECURE diferido: rompería las capturas del usuario).
- Los tests de widgets NO deben tocar BD real (fake-async se cuelga): override de
  `appLockEnabledProvider`/`settingsRepositoryProvider` con dobles.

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
