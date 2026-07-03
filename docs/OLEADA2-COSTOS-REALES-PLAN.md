# GUACA — Oleada 2 (resto): costos reales, recordatorios y suscripciones

> **Estado: ✅ COMPLETA** (los 5 slices commiteados en `main`; slice 4 `a53f232`,
> slice 5 `1472535`, 2026-07-02). Plan original del 2026-06-24.
> **Origen:** el fundador pidió "todo lo que quede para la Oleada 2" tras cerrar N36/N37
> (las 4 etapas, esquema v14, 278 tests, `c1b694c`).
> **Relación:** aterriza los ítems pendientes de `docs/ROADMAP-V2-FLUJOS.md` §5 (Oleada 2)
> que no se hicieron dentro de N36/N37. Basado en el mapeo multi-agente de los 7
> subsistemas (crédito, recurrencias, DTI, transacciones, reportes, esquema, UI).

## Lo que YA quedó hecho dentro de N36/N37 (no se repite)
- ✅ Decisión N36/N37 (tarjeta vive solo como `Credit`).
- ✅ MSI / compra diferida (Etapa 3, Modelo C, `InstallmentPurchases`).
- ✅ Patrimonio neto en el tiempo (Etapa 4, `NetWorthSnapshots`).
- ✅ % utilización de cupo + salud de tarjeta (Etapa 1).

## Lo que falta de Oleada 2 (este plan) — 5 slices

Cada slice sigue el patrón establecido del proyecto: **implementar → tests →
revisión adversarial multi-agente (workflow) → verificación en emulador → commit →
actualizar memoria/docs**. Las migraciones se secuencian de a una por slice (todas
aditivas: columna nullable o tabla nueva; ninguna requiere `TableMigration`).

### Slice 1 — Recordatorio de corte vs. límite de pago  *(SIN migración)*
- **Qué:** "Tu tarjeta corta el día X; paga antes del día Y para no pagar intereses."
- **Por qué primero:** lo más pequeño, sin esquema, alto valor (refuerza `min_payment_trap`).
- **Dónde:** `PaymentReminderService.refreshSchedule` (`payment_reminder_service.dart:33-51`)
  hoy solo agenda por `paymentDueDay`. Añadir un 2º recordatorio por `credit.cutDay`
  (ya almacenado, hoy solo se muestra en `credit_tile.dart:187-201`), con clave de dedup
  distinta `credit-cut:<id>` (la fórmula de id en `:90` ya admite claves arbitrarias).
  Reusar `nextDayOfMonthOnOrAfter` (`recurrence_schedule.dart:66`) / `_nextReminderAt`.
  Alarma **inexacta** (no pedir permiso exacto). Texto en `:41-45`.
- **Esquema:** ninguno. **Tutorial:** ajustar el copy del paso de Deudas si aplica.

### Slice 2 — Cuota de manejo  *(esquema v14→v15)*
- **Qué:** recargo mensual fijo de la tarjeta ($25k–$50k tradicionales; Nu/RappiCard $0).
- **Esquema:** columna nullable `cuotaManejo` (IntColumn, pesos) en `Credits`
  (`credits_table.dart`, bloque solo-tarjeta) + columna `cuotaManejoChargedThrough`
  (DateTime nullable) para idempotencia del cargo mensual. Migración `if (from < 15)` con
  `_addColumnIfMissing` (patrón v7). Bump `schemaVersion` a 15.
- **DTI (clave):** sumar la cuota al `minimumNow` por tarjeta — el banco cobra
  `mínimo + manejo`, no `max`. Añadir campo aditivo `fixedFee` a `PlanDebt`
  (`payoff_strategy.dart:53`) y cambiar `minimumNow` (`:72`) a
  `minSpec.minimumFor(...) + fixedFee`. **Trampa:** el clamp del simulador
  `min(minimumFor, due)` (`:254`) puede tragarse la cuota si el rotativo es ~0 →
  la cuota debe ir por fuera de ese tope (a nivel `monthlyBudget`).
- **NO tocar** `PlanDebt.balance` ni `totalBalanceOf` (`account_providers.dart:51`):
  la cuota es flujo futuro, no capital adeudado hoy. Solo se vuelve deuda real cuando
  **se cobra** como expense mensual.
- **Cargo automático:** una pasada en `RecurringEngineService.runDueAutoRegistrations`
  (`recurring_engine_service.dart:24`) que, por tarjeta activa con `cuotaManejo>0`,
  postea un `expense` (`createTransaction` con `creditId`) por cada mes pendiente y
  avanza `cuotaManejoChargedThrough` (dedup idempotente, sin reinventar el engine).
  Categoría: nueva default **"Comisiones y cargos"** (bucket `need`) + backfill
  (patrón v9→v10). **Esta categoría la reusa la Slice 3.**
- **UI:** campo en `credit_form_sheet.dart` (tras Cupo/fechas) + línea
  "esta tarjeta te cuesta $X/mes solo por tenerla" en `credit_tile.dart` (`_CardExtras`).
- **Tutorial:** paso/copy.

**Slice 2 — estado:** ✅ implementada. Review adversarial (workflow, 4 dimensiones):
14 hallazgos confirmados. **Atendidos:** doble cobro por concurrencia (guard
`_inFlight`) + ventana de crash (cobro+avance en una `_db.transaction`); auto-saldado
que cortaba la cuota (no auto-saldar una tarjeta con `cuotaManejo>0`, como con planes
activos); demo cosmético. **Por diseño / aceptados (documentados):** el catch-up postea
fechado en meses pasados (igual que `_materializeAll` del auto-registro); el eco del
%-mínimo de la cuota el mes que se cobra (acotado por `%·cuota`); borrar un cargo de
cuota no rebobina `cuotaManejoNextCharge` (igual que el auto-registro). **Diferidos
(low):** la categoría "Comisiones y cargos" se busca por **nombre** → si el usuario la
renombra/archiva, los cargos futuros caen "sin clasificar" (fail-soft, no rompe); sin
marcador visual de "auto-generado" en la fila del movimiento (la nota lo dice).

### Slice 3 — Comisiones y 4×1000 + medio/canal  *(esquema v15→v16)*
- **Qué:** costo opcional y **automático** del 4×1000 (0,4%) y comisiones en
  transferencias/retiros; campo `medio` (Bre-B/PSE/débito/efectivo).
- **Esquema:** columnas nullable `fee`, `gmf`, `medio` en `Transactions`
  (`transactions_table.dart`, junto a `recipientName`) + `linkedTransactionId`
  (self-FK, onDelete setNull) para el micro-gasto vinculado. `if (from < 16)` con
  `_addColumnIfMissing`. Bump a 16.
- **Reglas GMF (no cobrar a ciegas):** el 4×1000 **no** aplica a movimientos entre
  cuentas propias del mismo banco, **ni** a pagos de tarjeta (`toCreditId`); exención
  350 UVT/mes en cuenta de ahorro marcada. → auto-sugerir, opt-in, suprimir donde no aplica.
- **Mecánica:** UNA sola vía para no doble-descontar — el micro-gasto vinculado mueve
  su propio dinero vía `_applyMovement`; NO sumar además un `_applyDelta` de la comisión.
  Reversa simétrica en `updateTransaction`/`deleteTransaction`.
- **UI:** rama transfer de `transaction_entry_sheet.dart` (tras destino) + tasa GMF
  configurable en Ajustes (`settings_screen.dart:71-104`, patrón `_RateTile`).
  Reusar la categoría "Comisiones y cargos" de la Slice 2.

**Slice 3 — estado:** ✅ implementada (modelo **"Fiel y completo"** elegido por el
fundador). Esquema **v16**. El 4×1000 y la comisión = micro-gastos ligados
(`linkedTransactionId`) a "Comisiones y cargos"; `computeGmf` puro con exención de
350 UVT/mes (cuenta de ahorro marcada `gmfExempt`), mismo-banco y pago-de-tarjeta;
`medio` (Bre-B/PSE/…). Tasa `gmf.rate` editable en Ajustes. Review adversarial
(workflow, 4 dim, 13 hallazgos). **Atendidos:** (HIGH) editar una transferencia con
costos dejaba el 4×1000 obsoleto → transferencia-con-costos y costo-hijo **solo
lectura** (eliminar y recrear); el cupo de 350 UVT ya **no** lo consumen mismo-banco
ni pagos de tarjeta (`monthlyDebitsFromAccount` los excluye); el origen exento por
defecto recalcula `monthlyDebits` **fresco en `_save`** (no subcobra al abrir-y-
guardar); el comodín "otra" se trata como banco desconocido (`gmfInstitutionOf`).
**Diferido (low):** medio custom mostraría "—" (latente: hoy nadie escribe medios
fuera del catálogo). 323 tests, emulador OK (app bootea en v16). UI del 4×1000
verificada por widget test determinista (más fiable que conducir el form).

### Slice 4 — CreditPayments: desglose capital/interés + fuente  *(esquema v16→v17)*
- **Qué:** trazabilidad "¿cuánto capital/interés pagué este año?" + "pagué la Visa desde Nequi".
- **BIFURCACIÓN DE MODELO (consultar al fundador, con previews):**
  - **(1) Informativo:** la tabla guarda el desglose por pago, pero el balance sigue
    bajando por el monto completo (no rompe la mecánica actual). `interestPortion =
    round(saldoAnterior × tasaMensual)` capeado, `principalPortion = amount − interest`.
  - **(2) Acumulación:** el balance acumula interés y el pago baja solo el capital
    (cambia el modelo de dinero ya enviado). Más fiel pero rompe comportamiento.
  - El rotativo HOY **no** acumula interés en `currentBalance` (solo cargos/pagos
    explícitos) → la Opción 1 es la natural y no-rompedora; la 2 es una decisión grande.
- **Fuente de pago:** la cuenta origen **ya** se captura (`createTransfer` `fromAccountId`).
  CreditPayments añade el desglose + el historial dedicado.
- **Cuidado doble conteo:** los pagos **ya** son transacciones (`toCreditId`). La tabla
  debe complementar, no duplicar. Decisión de diseño al construir.
- **UI:** acción "Ver pagos" en `debts_screen.dart` `_creditActions` →
  `CreditPaymentsScreen` (patrón `debt_history_screen.dart`).

**Slice 4 — estado:** ✅ implementada (esquema **v17**, commit `a53f232`). Modelo
**"Informativo (no rompe)"**: tabla `CreditPayments` (foto por pago: `amount`,
`interestPortion`, `balanceBefore`, `paidAt`; FK `transactionId` unique+cascade)
escrita por `TransactionRepository` dentro de la misma transacción del dinero;
dominio puro `payment_split.dart`; pantalla "Ver pagos" (Deudas y Deudas
saldadas) con totales del último año con pagos. Review adversarial (workflow,
4 dim, 22 agentes): 13 confirmados, atendidos — el HIGH: editar cualquier cosa
de un pago re-fotografiaba con el saldo VIVO (corrompía el histórico e
inventaba desglose a pagos pre-v17) → ahora la foto histórica se conserva
(re-parte sobre el `balanceBefore` guardado solo si cambió el monto; pre-v17
sigue sin foto). Además: respaldo JSON ahora itera `allTables` (entran las 5
tablas que faltaban) + guard de no-transfer-con-destino + filtro type=transfer
en la lectura. **Aceptado por diseño:** el abono sin cuentas (`registerPayment`)
no deja movimiento ni desglose (el empty state lo explica); la estimación no
prorratea días ni versiona la tasa (rotulada "estimado"). 359 tests, emulador
OK (pago $300.000 = $279.757 capital + $20.243 interés).

### Slice 5 — Suscripciones zombie + grupo Ocio  *(esquema mínimo/ninguno)*
- **Qué:** heurística **local** "posible suscripción — ¿todavía la usas?" + alerta
  agregada de Ocio (cubo `want`).
- **Datos:** falta una consulta multi-mes → `TransactionRepository.watchBetween` o
  fan-out tipo `monthlyFlowProvider` (`reports_providers.dart:112`).
- **Heurística pura** `detectRecurringExpenses`: agrupar por descripción normalizada
  (`recipientName`→`note`, lower/trim), ≥3 ocurrencias en meses distintos, monto ±10-15%,
  cadencia ~mensual. Degradar con elegancia (recipientName es esparso).
- **Descarte:** lista de claves descartadas en `UserSettings` (JSON, sin esquema nuevo).
- **Ocio:** extender `BudgetAlertService.onExpenseRecorded` (`budget_alert_service.dart:34`)
  con un cap a nivel cubo `want` = ingreso × `BucketPreset.recommendedFor(want)`; dedup
  `año-mes-want-nivel`. Sin tabla nueva.
- **UI:** tarjeta "posible suscripción" en Reportes/Inicio + alerta calmada (sin rojo).
- **Tutorial:** paso (regla features↔tutorial).

**Slice 5 — estado:** ✅ implementada (sin esquema, commit `1472535` — cierra la
Oleada 2). (A) `detectSubscriptions` puro (reports/domain): agrupa por nombre
normalizado (acentos plegados), ±15% de la mediana, ≥3 meses sin huecos >1 mes,
**~1 cobro/mes** (HIGH del review: un pago semanal/quincenal no es suscripción
— su "~$X/mes" mentiría 2-4×), vigente ≤2 meses; excluye costos ligados,
cuotas, cargos del sistema y **categorías `need`** (arriendo/pensión no son
"¿todavía la usas?"). Tarjeta en Reportes (top 5 + "y N más"), descarte JSON en
`UserSettings` con transacción, **Deshacer** (SnackBar + `undismissSubscription`)
y `semanticsLabel` por fila; anti-flash de descartadas. (B) Alerta agregada de
gustos en `BudgetAlertService` (85/100 del tope = ingreso × preset, dedup por
mes/nivel con limpieza al bajar); denominador de mes pasado = ingreso REAL del
mes (`incomeFor`, la misma regla de la BucketsCard); `statusFor` pasó a left
join (el gasto con tarjeta contaba en el semáforo pero no en la alerta); el
motor de recurrencias dispara los avisos vía gancho `onExpenseCreated`.
**Diferidos (low, documentados):** subida de precio >15% oculta temporalmente
al sospechoso (se re-basa al salir los cobros viejos de la ventana);
`DateTime.now()` capturado si Reportes queda abierto al cruzar de mes; la lista
de descartes no se poda; dedup del cubo obsoleto al re-clasificar want→need.
380 tests, emulador OK (Netflix detectado y descartado en vivo).

## Riesgos transversales
- **build_runner:** tras cada cambio de tabla, `dart run build_runner build
  --delete-conflicting-outputs` y **commitear el `.g.dart`** (footgun #1).
- **Test de migración por bump** (`migration_test.dart`, patrón downgrade-reopen).
- **Demo del emulador** (`robot.dart seededDemoDatabase`): extender para ejercitar
  cada feature nueva (cuota de manejo, 4×1000, pago con desglose).
- **Tono calmado:** opcional, automático, "de un vistazo"; nunca formularios obligatorios
  ni alertas rojas culpabilizadoras.
