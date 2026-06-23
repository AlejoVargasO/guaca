# CONCERNS — GUACA

Fronteras conocidas, trampas y deuda. Revisa esto antes de tocar deudas, tarjetas, dinero agregado o
notificaciones.

## Frontera nº1: tarjeta-cuenta ↔ `Credit` (N36/N37) — SIN RESOLVER
Una tarjeta de crédito puede existir como `Account(tarjetaCredito)` **y** como `Credit` (mundos
separados: "Tu dinero" usa cuentas; "Tus deudas"/DTI usa `Credit`). Registrarla en ambos la **cuenta
doble**, y pagarla por transferencia reduce `Account.balance` pero **no** `Credit.currentBalance`
(deuda fantasma en el DTI). **No expongas métricas agregadas de patrimonio neto / deuda total hasta
resolver esto** (decisión nº1 del roadmap v2; recomendación: unificar — la tarjeta vive solo como
`Credit`). Afecta también fondo de emergencia y cubos 50/30/20.

**Cómo lo sortean los cubos 50/30/20 y el fondo (Oleada 1):** a propósito **no** usan
patrimonio neto agregado. Los **cubos** reparten el **flujo** del gasto del mes por `bucket` de
categoría (+ transfers a cuenta de ahorro como "ahorro", con guard anti ahorro→ahorro) sobre el
**ingreso** del mismo periodo (estable en el mes en curso, real en meses pasados); no suman
cuentas±créditos. El **fondo de emergencia** mide el progreso contra el saldo de **una** cuenta de
ahorro (la ligada, o la suma de las de ahorro), no contra el neto. Así ninguna métrica de v2 toca
el doble conteo N36/N37 hasta que se cierre la decisión nº1. Pagos de `Credit` **no** son
`Transaction`, así que el cubo "ahorro" no los cuenta (no hay abono-a-deuda en el 20% todavía).

## Dinero y saldos
- El `balance` de una **tarjeta de crédito** es la deuda como magnitud **positiva**; el efecto de un
  movimiento va **invertido** (gasto sube deuda, abono la baja). Toda mutación de saldo DEBE pasar por
  `TransactionRepository` (hallazgo N1: sin esto, comprar "pagaba" la tarjeta). No repliques esa lógica.
- Pagar a un **tercero** por transferencia es un **GASTO con categoría**, no un `transfer` (si no, queda
  invisible en reportes). Por eso existe `Transaction.recipientName` + el toggle "¿es cuenta mía?".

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

## Cosméticos / menores conocidos
- Tarjetas con mínimo %-del-saldo y piso 0: el saldo cae a 0 por redondeo ("no se acaba" visual).
- Parpadeo transitorio de barras en 0 mientras cargan los streams (se autocorrige).
