# GUACA — Roadmap v2: Flujos de dinero, recurrencias e inteligencia financiera

> **Estado:** propuesta para discusión y planeación (no comprometida).
> **Fecha:** 2026-06-22.
> **Origen:** sesión de discovery con el fundador sobre cómo modela GUACA el flujo de
> dinero real en Colombia, + investigación multi-agente (código actual, mecánicas
> colombianas y marcos de finanzas personales).
> **Relación:** complementa `INVESTIGACION-FUNDACIONAL.md` (§11 roadmap) y aterriza la **v2**
> tras cerrar la v1 local-first (Fases 0–6) y la feature de **transferencias** (`1183f73`).

---

## 1. Idea-fuerza

El diferenciador de GUACA **no es "otra app de gastos"**: es una app **calmada** que
**entiende la plomería financiera colombiana de verdad** — distingue mover plata propia
de pagarle a un tercero, modela MSI / cuota de manejo / 4×1000 / fecha de corte, y
convierte el **motor de deudas que ya existe** en **recordatorios y consejos sin culpa**
("de un vistazo, ¿me alcanza este mes?").

Dos conclusiones que ordenan todo:

1. **Casi todo el valor diferenciador es local-first y factible ya.** Solo los *consejos
   redactados* por IA esperan a la Fase 7 (la IA es capa de **redacción**, no de cálculo).
2. **Falta una pieza-cimiento que desbloquea la mitad de los escenarios: un motor de
   recurrencias** (`RecurringRule`).

**Corrección de alcance respecto a transferencias (`1183f73`):** la feature actual cubre
bien **mover dinero entre cuentas propias** (S1) y el **retiro de cajero** (S5). Pero
**pagarle a una persona por transferencia (S4) NO es una transferencia entre cuentas: es
un GASTO con categoría.** Hoy, registrarlo como `transfer` vuelve ese gasto invisible en
reportes. Es el primer ajuste de la Oleada 1.

---

## 2. Estado actual relevante (lo que ya existe)

- **`Account`** (cuentas): `efectivo, cuentaBancaria, billetera, tarjetaCredito, ahorro, otro`;
  `balance` entero; `signedBalance` (la `tarjetaCredito` cuenta como **pasivo/negativo**).
- **`Transaction`**: `income`, `expense` y **`transfer`** (entre cuentas propias; mueve
  origen→destino, no infla flujo; pagar una tarjeta-cuenta por transferencia reduce su
  saldo-deuda). Campos `accountId` (origen) y `toAccountId` (destino).
- **`Credit`** (motor de deudas, **separado** de `Account`): `tasaEa`, `currentBalance`,
  `minPaymentFloor`, `modality`, `paymentDueDay`. Motor en `lib/core/finance/`
  (amortización francesa capital/interés, `rate_conversion`, `min_payment_trap`) y
  `lib/features/debts/domain/` (`payoff_strategy` bola de nieve/avalancha, `dti`,
  `payoff_time`). **El motor SÍ calcula interés** para simulación/plan, pero el registro
  de un pago real **solo resta del saldo** (no guarda desglose capital/interés).
- **`InformalDebt`** (+entries): gota a gota, fiado, préstamos de personas; `iOweThem`/`theyOweMe`.
- **`Budgets`**: presupuesto mensual por categoría con semáforo 60/85.
- **`Reports`**: torta de gastos por categoría, barras de flujo, burndown de deuda, tasas usura/UVT.
- **Notificaciones**: `flutter_local_notifications`, hoy **solo** para alertas de presupuesto.
- **`FinancialParameters`** (usura, UVT) · **`UserSettings`** (ingreso manual, flag tutorial).
- **Driver E2E** (`drive-guaca`) para verificar visualmente.

**Frontera conocida (N36/N37)** — `lib/features/accounts/presentation/account_format.dart`:
una tarjeta de crédito puede vivir como `Account(tarjetaCredito)` **y** como `Credit`,
mundos separados. "Tu dinero" usa cuentas; "Tus deudas"/DTI usa `Credit`. Registrarla en
ambos la **cuenta doble**. Unificarlas es la decisión de producto nº1 (ver §4).

**NO existe hoy:** motor de recurrencias, recordatorios por fecha de pago, modelado de
MSI, comisiones/4×1000 en movimientos, distinción pago-a-tercero vs. transferencia-propia,
50/30/20, detección de suscripciones, fondo de emergencia, gasto fijo con cuenta/medio,
patrimonio neto en el tiempo, metas de ahorro.

---

## 3. Los 17 escenarios → 5 temas

Mapa de los escenarios planteados por el fundador a los temas:

| Tema | Escenarios |
|---|---|
| A. Mover dinero: propio vs. tercero vs. retiro | S1, S4, S5, S6, S11 |
| B. Tarjetas y créditos: capital/interés, MSI, cuota de manejo | S2, S3, S7 |
| C. Motor de recurrencias + recordatorios por fecha | S8, S9, S10, S14 |
| D. Inteligencia financiera sin culpa | S12, S13, S15, S16 |
| E. Mejoras adicionales del research | S17 |

### TEMA A — Mover dinero: propio vs. tercero vs. retiro  [S1, S4, S5, S6, S11]

- **Hoy:** `transfer` mueve origen→destino atómicamente, no infla flujo, y reduce la
  deuda-saldo si el destino es una tarjeta-cuenta (S1, S5 ✓). `accountId`/`toAccountId`
  registran origen/destino (S11 parcial).
- **Brecha:**
  - **S4 (crítica):** pagarle a un tercero por Bre-B/Nequi **es un `expense` con categoría**,
    no un movimiento entre cuentas propias. Hoy queda invisible si se usa `transfer`.
  - **S6/S11:** un retiro de otra red cuesta ~$6.301 y, si la cuenta es gravable, suma
    4×1000; el `transfer` mueve el monto exacto **sin** comisión ni GMF. Y al pagar un
    `Credit` no se registra **con qué cuenta** se pagó.
- **Propuesta:**
  - Toggle **"¿es una cuenta mía?"** en el flujo de transferencia. **No** → `expense` con
    `categoryId` obligatorio + `recipientName` opcional. **Sí** → `transfer` como hoy.
    (Extender `Transaction` con `recipientName`; **sin** tabla nueva.)
  - Campos opcionales **`fee`** y **`gmf`** en `createTransfer()`: descuentan del origen y,
    opcional, se reflejan como micro-gasto vinculado (`linkedTransactionId`). De un vistazo:
    *"esta transferencia te costó $X en 4×1000"*.
  - Campo opcional **`medio`/`canal`** en `Transaction` (Bre-B, PSE, débito, efectivo).
  - Al registrar pago de `Credit`, aceptar **`accountFromId`** ("pagué la Visa desde Nequi").
  - Retiro (S5) sigue siendo `transfer` banco→efectivo; basta una etiqueta "Retiro" para reportes.

### TEMA B — Tarjetas y créditos: capital/interés, MSI, cuota de manejo, frontera Account↔Credit  [S2, S3, S7]

- **Hoy:** el motor calcula interés para el plan, pero `registerPayment()` solo resta del
  `currentBalance`: **no** desglosa capital/interés ni hay historial. **No** existe MSI ni
  cuota de manejo. Persiste la frontera N36/N37.
- **Brecha:**
  - **S2 (alta):** no hay tabla de pagos; el usuario no puede saber "¿cuánto capital aboné en 2025?".
  - **S3 (alta):** MSI es masivo (Éxito, Falabella, bancos). Sin modelarlo el simulador
    **sobrestima el interés** (asume tasa donde es 0%) y el DTI miente. Mecánica real: el
    **cupo** se descuenta por el total de inmediato, pero al **flujo de caja** solo le pega
    la cuota del mes; el "pago total" del extracto **no** liquida las cuotas futuras del diferido.
  - **S7 (media):** cuota de manejo mensual fija ($25k–$50k bancos tradicionales; **Nu y
    RappiCard $0**); hoy el usuario crearía 12 gastos/año a mano.
- **Propuesta:**
  - Tabla **`CreditPayments(id, creditId, amount, date, principalPortion, interestPortion,
    accountFromId, sourceType, note)`**. En `registerPayment()`:
    `interestPortion = round(saldoAnterior × tasaMensual)` desde el último pago,
    `principalPortion = amount − interestPortion` (capeado ≥0). Trazabilidad (S2) + fuente (S11).
  - **MSI (S3):** entidad de **compra diferida** sobre `Credit` — `valorOriginal`,
    `numCuotas`, `cuotasPendientes`, `valorCuotaMes`, `tasa` (0 si MSI). El cupo se reduce
    por el total; el motor genera la cuota del mes como obligación y **no** aplica interés si
    `tasa=0`. Se modela como una `RecurringRule` finita (Tema C). **Migración de esquema.**
  - **Cuota de manejo (S7):** campo `cuotaManejo` (mensual) en la tarjeta; el motor la suma
    al saldo-deuda y al DTI cada mes. De un vistazo: *"esta tarjeta te cuesta $35.000/mes
    solo por tenerla — ¿la usas?"*.
  - **Frontera (decisión §4):** unificar/vincular tarjeta-cuenta ↔ `Credit` con
    `linkedAccountId`, porque hoy una transferencia a la tarjeta-cuenta reduce `Account.balance`
    pero **no** `Credit.currentBalance` → deuda fantasma en DTI.

### TEMA C — Motor de recurrencias + recordatorios por fecha  [S8, S9, S10, S14]  — **el cimiento**

- **Hoy:** **no existe** motor de recurrencias ni recordatorios por fecha.
  `flutter_local_notifications` solo alimenta el `BudgetAlertService`. `Credit.paymentDueDay`
  existe pero **nadie lo lee para alertar** (S8). `InformalDebt` **no tiene** fecha de pago
  pactada (S10 parcial). Gastos fijos (S9) y repartidos entre cuentas (S14) son 100% manuales.
- **Brecha:**
  - **S8 (alta):** sin recordatorio de fecha límite, se olvida pagar la tarjeta → interés
    cercano a usura + daño en Datacrédito. **La notificación más valiosa.**
  - **S9 (alta):** servicios/arriendo son 30–50% del presupuesto; recordarlos a mano es justo
    lo que una app calmada debe quitar.
  - **S10 (media):** gota a gota se paga "cada viernes"/"día 15"; sin fecha no hay recordatorio.
  - **S14 (media):** "Arriendo 2.5M" sin saber que 1.5M fue nómina y 1M tarjeta.
- **Propuesta — este es el cimiento:**
  - Tabla **`RecurringRule`**: `name, type, amount, categoryId, accountId, frequency
    (mensual/quincenal/semanal/anual), dayOfMonth, startDate, endDate?, isActive,
    lastExecutedDate, nextDueDate`. La **quincena** es esencial (salarios quincenales).
  - **Provider diario** que detecta vencidas (`nextDueDate <= hoy`) con dos modos: (a)
    recordatorio "¿Ya pagaste el arriendo?" → un toque crea la `Transaction`; (b) auto-registro
    para gastos 100% fijos.
  - **`PaymentReminderService`** que lee `Credit.paymentDueDay` (S8), `RecurringRule.nextDueDate`
    (S9) e `InformalDebt.nextPaymentDate` (S10 — añadir `paymentFrequency`/`nextPaymentDate`).
    Dedup `"credit:{id}:{año}-{mes}"`, canal `importance: high`.
  - **Previsión de caja calmada** (patrón "In My Pocket"): una línea — *saldo disponible −
    fijos pendientes del mes = $X*. Reúsa `MonthlyFlow`.
  - **S14:** añadir desglose por cuenta a los reportes ("Arriendo 2.5M — Nómina 1.5M, Tarjeta 1M").
    La cuota de manejo (S7) y MSI (S3) son casos particulares de `RecurringRule`.

### TEMA D — Inteligencia financiera sin culpa: 50/30/20, ocio, suscripciones, fondo de emergencia  [S12, S13, S15, S16]

- **Hoy:** reportes por categoría **sin** comparación con un modelo recomendado (S12 no existe).
  `BudgetAlertService` alerta por categoría individual (S15 parcial) pero **no** agrupa "Ocio".
  **No** existe detección de suscripciones (S13) ni fondo de emergencia (S16).
- **Principio rector (del research): informar, no juzgar.** Calificar genera culpa y abandono.
- **Propuesta:**
  - **50/30/20 (S12):** campo **`bucket`** (necesidad/deseo/ahorro) **en la categoría**
    (cero fricción), con default sensato. Preset elegible **50/30/20 o 70/20/10** (mejor para
    ingreso informal/bajo) en `UserSettings`. Tres barras % real vs. recomendado con el
    semáforo existente. El cubo "ahorro" se nutre de los `transfer` a cuenta de ahorro.
  - **Ocio (S15):** grupos de categoría (Ocio = Entretenimiento+Restaurantes+Suscripciones…);
    el `BudgetAlertService` agrega por grupo de forma informativa, sin rojo agresivo.
  - **Suscripciones (S13):** heurística **local** sobre lo ya registrado — agrupar `expense`
    por (categoría + descripción normalizada); ≥3 ocurrencias, monto ±10–15%, cadencia ~mensual
    → "posible suscripción". Nudge calmado **"¿Todavía la usas?"** [Mantener / Marcar para
    cancelar]. **Sin** cancelación-concierge (eso es backend).
  - **Fondo de emergencia (S16):** **autocalculado** = gastos en categorías `bucket=necesidad`
    promediados 2–3 meses × **6 meses** (default Colombia; ajustable 3–12). **Meta opcional**
    con barra de progreso ligada a una cuenta de ahorro. Diferenciador alto.

### TEMA E — Mejoras adicionales del research  [S17]

- **Metas / sinking funds** [local, esfuerzo bajo, diferenciador alto]: entidad
  `Goal(nombre, monto, fecha)` → aporte mensual sugerido. El fondo de emergencia es una meta
  pre-rellenada.
- **Patrimonio neto en el tiempo** [local, medio]: ya tienes casi todo (`signedBalance` +
  `Credit.currentBalance` + `InformalDebt`); falta **snapshot mensual** + gráfico. **Bloqueado
  por N36/N37** (doble conteo).
- **% utilización de cupo / Datacrédito** [local, bajo]: capturar `cupoTotal`; semáforo
  <30% / 30–50% / >50% con aviso *"baja el saldo antes del corte para mejorar tu puntaje"*.
- **Fecha de corte vs. límite de pago** [local, medio]: `fechaCorte` + `fechaLimitePago`;
  recordatorio *"corta el 15, paga antes del 5 para no pagar intereses"*. Refuerza `min_payment_trap`.
- **Avances en efectivo** [medio]: interés desde día 1, sin gracia, **sin** 4×1000 — distinto de una compra.
- **What-if inverso** ("si pago $X/mes, ¿en cuántos meses?"), **consolidación de deudas**,
  **exportación anual** para DIAN — incrementales sobre el motor existente.
- **Consejos personalizados** [backend/IA Fase 7]: las heurísticas del Tema D generan las
  señales; **Claude solo redacta** el consejo en tono calmado colombiano.

---

## 4. Decisiones de producto grandes (pendientes)

1. **Frontera tarjeta-cuenta ↔ `Credit` (la decisión nº1, N36/N37).** Hoy una tarjeta puede
   contarse doble y pagarla por transferencia desincroniza la deuda del DTI.
   - **(a) Unificar** — las tarjetas viven **solo** como `Credit`; "Tu dinero" las muestra como
     pasivo calculado. Más limpio; desbloquea patrimonio neto, fondo de emergencia y cubos sin
     doble conteo.
   - **(b) Vincular** — `Credit.linkedAccountId` + sincronización de saldos al transferir. Menos
     disruptivo, pero arrastra el riesgo.
   - **Recomendación: (a)**, antes de exponer cualquier métrica agregada de patrimonio/deuda.
2. **Pago-a-tercero vs. transferencia-propia:** toggle "¿es una cuenta mía?"; recomendado
   **extender `Transaction`** (con `recipientName`) en vez de tabla aparte.
3. **Modelado de MSI:** **compra diferida** ligada a `Credit` (`cuotasPendientes`,
   `valorCuotaMes`, `tasa=0`) que el motor de recurrencias vuelve obligación mensual sin interés.
   Cambia el esquema (migración + build_runner); es la pieza más grande ausente.
4. **Hasta dónde modelar costos reales (4×1000 y comisiones)** sin romper la filosofía calmada.
   Recomendado: **opcionales y automáticos** (acumulado mensual contra el tope de exención),
   nunca formulario obligatorio.
5. **Frontera local vs. backend/IA.** Confirmar que **todo el diferenciador de v2 cabe en
   local-first** y la IA (Fase 7) es capa de **redacción de consejos**, no de cálculo.

---

## 5. Roadmap en oleadas

### Oleada 1 — Cimiento + quick-wins diferenciadores  *(todo local)*
- **[local] Motor de recurrencias** `RecurringRule` + provider diario. *Desbloquea casi todo.*
- **[local] Recordatorios por fecha** (extender notificaciones): fecha límite de tarjetas (S8),
  recurrencias (S9). **La notificación más valiosa.**
- **[local] Pago-a-tercero vs. propio** (toggle + `recipientName`) (S4) — bajo esfuerzo, alto impacto.
- **[local] Cubos 50/30/20** + preset 70/20/10 (S12) — vía campo `bucket`, casi gratis.
- **[local] Metas / fondo de emergencia autocalculado** (S16, E) — diferenciador alto, esfuerzo bajo.

### Oleada 2 — Profundizar deudas y costos reales  *(local)*
- **[local] Decisión N36/N37** implementada (unificar/vincular) → desbloquea patrimonio neto.
- **[local] `CreditPayments`** con desglose capital/interés (S2) + fuente de pago (S11).
- **[local] MSI** como compra diferida sobre el motor de recurrencias (S3).
- **[local] Cuota de manejo** + `fechaCorte`/`fechaLimitePago` + % de cupo (S7, E).
- **[local] Comisiones/4×1000** opcionales en transferencias y retiros (S6).
- **[local] Suscripciones zombie** (heurística) + grupos de categoría para alerta de Ocio (S13, S15).
- **[local] Patrimonio neto** (snapshots) — *después* de N36/N37.

### Oleada 3 — Inteligencia avanzada  *(backend/IA, Fase 7)*
- **[backend/IA] Consejos personalizados** redactados por Claude sobre las señales locales.
- **[backend/IA] Push del lado servidor** (recordatorios, cambios de usura/UVT).
- **[backend/IA] Cancelación-concierge** y detección automática tipo Rocket Money.
- **[local/backend] Consolidación de deudas, what-if inverso, exportación anual DIAN** — incrementales.

---

## 6. Riesgos y trampas

- **Doble conteo de tarjeta (N36/N37) — riesgo nº1.** Contamina patrimonio neto, fondo de
  emergencia y cubos. **No exponer métricas agregadas de patrimonio/deuda hasta cerrar la decisión 1.**
- **Complejidad que choca con la filosofía calmada.** 4×1000, comisiones, MSI, fechas de corte…
  todo fiel pero puede abrumar. Regla: **opcional, automático, "de un vistazo"**; nunca
  formularios obligatorios. Pocas alertas valiosas > muchas alertas ruidosas.
- **El 4×1000 y sus exenciones.** No grava transferencias entre cuentas propias del mismo
  titular/banco, **no** grava pagos con tarjeta de crédito, exención **350 UVT/mes (~$18,3M en
  2026)** solo en cuenta de ahorro *marcada*; cuentas corrientes desde el primer peso.
- **Tono que regaña.** Informar, no juzgar (sin "grading"). Las advertencias de ocio/fondo deben
  ser conciencia pasiva, no alertas rojas culpabilizadoras.
- **Sobre-prometer detección de suscripciones.** Con entrada manual, depende de descripciones
  consistentes; presentarlo como *"posible suscripción"*. La versión completa tipo Rocket Money
  requiere agregación bancaria → no es v2.
- **MSI mal modelado distorsiona el DTI** (sobrestima interés donde es 0%) — y el DTI es el
  corazón del motor de deudas. Vale la pena hacerlo bien.
- **Migraciones de esquema.** `CreditPayments`, MSI, `RecurringRule`, cubos, metas implican
  varios bumps de versión Drift + build_runner; secuenciarlos para no acumular migraciones frágiles.

---

## Apéndice — Hechos de Colombia para el modelado (verificar vigencia antes de implementar)

- **4×1000 (GMF):** 0,4% sobre movimientos financieros. Exención **350 UVT/mes** en **una**
  cuenta de ahorro marcada (≈ **$18.330.900** con UVT 2026 = $52.374). **No** aplica a pagos con
  tarjeta de crédito; **no** entre cuentas propias del mismo titular en el mismo banco; cuentas
  **corrientes** no tienen exención.
- **Cuota de manejo:** tradicionales ~$25.000–$50.000/mes; **Nu y RappiCard: $0**.
- **Retiro en cajero:** propio suele ser gratis; **otra red ~$6.000–$6.300**; cuentas nómina a
  menudo exentas; ahorros simple cobra.
- **Fecha de corte ≠ fecha límite de pago:** pagar el total antes de la fecha límite evita
  intereses; el pago mínimo dispara la trampa del interés (ya modelada en `min_payment_trap`).
- **MSI (meses sin intereses):** descuenta el **cupo** por el total al comprar, pero solo la
  **cuota del mes** afecta el flujo de caja; el "pago total" del extracto no liquida el diferido.

> Nota: las cifras de usura, UVT y demás parámetros viven en `FinancialParameters` y deben
> actualizarse desde ahí (y, en Fase 7, desde el servidor). Confirmar montos vigentes antes de
> construir cada pieza.
