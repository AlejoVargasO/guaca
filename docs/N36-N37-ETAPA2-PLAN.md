# N36/N37 — Etapa 2: plan de ejecución (el corazón de la unificación)

> **Estado:** ✅ **IMPLEMENTADA** (2026-06-23) en 6 sub-pasos commiteados a `main`
> (`4711f2e` esquema+migración 2a · `f581e6b` lecturas/joins · `6f05b64` repo lado-tarjeta ·
> `0893ed8` UI de captura · `c45dcda` Tu dinero+migración 2b+retiro de tarjetaCredito+abono ·
> sub-paso 6 limpieza/tutorial/review). Esquema en **v12**. Lección de la doc de drift: en
> `TableMigration`, las columnas **nuevas** (aunque sean nullable) DEBEN ir en `newColumns` o
> la copia intenta leerlas de la tabla vieja (`no such column`). Lee `docs/N36-N37-UNIFICACION.md`
> (la decisión y el modelo). El texto que sigue es el plan original.
> **Objetivo:** la tarjeta vive solo como `Credit`. Un `Transaction` puede tener como "lado" una
> cuenta **o** una tarjeta-`Credit`. "Tu dinero" = activos − deudas. Migrar las cuentas-tarjeta
> existentes a `Credit` sin perder historial.

---

## 1. Esquema objetivo de `Transaction`

`lib/core/database/tables/transactions_table.dart`. Cambios:

- `accountId` → **nullable** (un gasto con tarjeta no tiene cuenta).
- **nuevo** `creditId` → `integer().nullable().references(Credits, #id)` con `@ReferenceName('transactions')`
  (la tarjeta que **carga** el movimiento: gasto con tarjeta).
- **nuevo** `toCreditId` → `integer().nullable().references(Credits, #id, onDelete: KeyAction.setNull)`
  con `@ReferenceName('incomingCreditPayments')` (la tarjeta que se **paga**: destino de un pago).

> Credits queda referenciada **dos veces** por Transactions → ambos FKs necesitan `@ReferenceName`
> distinto para que el manager de Drift no choque. `onDelete` de `creditId`: ver §7 (decisión abierta).

### Formas válidas (invariantes, validadas en repo/dominio — Drift no hace CHECK por tipo)

| Movimiento | type | accountId | toAccountId | creditId | toCreditId | efecto |
|---|---|---|---|---|---|---|
| Ingreso a cuenta | income | A | — | — | — | A.balance += amount |
| Gasto desde cuenta | expense | A | — | — | — | A.balance −= amount |
| **Gasto con tarjeta** | expense | — | — | C | — | C.currentBalance += amount (cuenta como gasto con categoría) |
| Transferencia propia | transfer | A | B | — | — | A −=, B += |
| **Pago de tarjeta** | transfer | A | — | — | C | A.balance −=, C.currentBalance −= (no infla flujo) |

Invariantes: income/expense → **exactamente uno** de {accountId, creditId}. transfer → accountId (origen,
siempre cuenta) + **exactamente uno** de {toAccountId, toCreditId}. (Avance en efectivo desde tarjeta =
futuro; no se modela aún.)

---

## 2. Migración v11 → v12

Dos partes, **en este orden**, dentro de `if (from < 12)`:

### 2a. Recrear `Transactions` (accountId nullable + 2 columnas nuevas)
SQLite **no** permite quitar el NOT NULL de una columna con `ALTER`. Hay que **recrear la tabla**.
Usar `m.alterTable(TableMigration(transactions, ...))` de Drift (recrea preservando datos):
- la nueva definición de la tabla ya trae `accountId` nullable + `creditId`/`toCreditId`;
- las columnas nuevas son nullable sin default → entran como `newColumns` o vía `columnTransformer`.
- **VERIFICAR la API exacta de `TableMigration` con Context7/drift docs antes de escribirla** (el
  patrón cambia entre versiones de drift; este repo usa `drift_dev ^2.34`).
- Añadir un test de migración v11→v12 (patrón de `migration_test.dart`): que datos viejos sobrevivan
  con `creditId`/`toCreditId` NULL y `accountId` intacto, y que se pueda insertar un gasto con
  `accountId` NULL + `creditId`.

### 2b. Migrar cuentas-tarjeta existentes → `Credit`

> **Decisiones best-effort de la migración 2b (implementadas, sin usuarios en producción):**
> sus **reglas recurrentes** se **borran** (`recurring_rules.accountId` es FK NOT NULL y el
> modelo de recurrencias no soporta tarjeta; el usuario las recrea como gasto recurrente desde
> una cuenta); sus **metas** ligadas se **desligan** (`goals.account_id` → NULL, a mano porque las
> FKs van apagadas en la migración); un **transfer con la tarjeta como ORIGEN** (avance de
> efectivo) se reasigna a `creditId` y `_applyMovement` lo trata como "la deuda sube" (reversible).

Para cada `Account` con `type = tarjetaCredito`:
1. Crear un `Credit(type: creditCard, name: cuenta.name, currentBalance: cuenta.balance,
   institutionCode: cuenta.institutionCode, tasaEa: <default>, isPaid: false)`. **Falta dato:** la
   cuenta no tiene tasa/cupo → usar una tasa por defecto (p. ej. la usura de consumo sembrada, o 0.28)
   y dejar cupo/fechas/mínimo en NULL para que el usuario los complete. Guardar el `id` del Credit nuevo.
2. Reasignar sus `Transaction`s (mapa cuenta-tarjeta → credit nuevo):
   - `expense` con `accountId = cuentaTarjeta` → `creditId = nuevoCredit`, `accountId = NULL`.
   - `transfer` con `toAccountId = cuentaTarjeta` (pagos a la tarjeta) → `toCreditId = nuevoCredit`,
     `toAccountId = NULL`.
   - `income`/otros con `accountId = cuentaTarjeta` (raro: reembolso) → `creditId = nuevoCredit`,
     `accountId = NULL`.
   - `transfer` con `accountId = cuentaTarjeta` (transferir DESDE la tarjeta, raro) → tratar como
     `creditId = nuevoCredit`, `accountId = NULL` (caso de borde, documentar).
3. Borrar la `Account(tarjetaCredito)`.

> **No hay usuarios en producción** (Play = Fase 7) → migración best-effort; aceptamos algo de
> limpieza manual (tasa/cupo a completar). Pero **no perder historial**: reasignar, no borrar
> movimientos. Probar con la BD de demo del founder. Posible doble registro (tarjeta como cuenta Y
> como Credit) → **no** auto-fusionar; el usuario dedupea (documentarlo).

> ¿Dónde corre 2b? En `onUpgrade` (idempotente: solo si quedan cuentas-tarjeta). Las FKs están
> apagadas durante la migración; las reasignaciones son `UPDATE` directos.

---

## 3. El linchpin: reescribir el join de lecturas

`transaction_repository.dart:26-39` (`_joins`) hoy:
```dart
innerJoin(accounts, accounts.id == transactions.accountId)   // ← DESCARTA accountId NULL
+ where(accounts.archived.equals(false))                      // ← null-unsafe con leftJoin
```
Cambiar a:
- `leftOuterJoin(accounts, ...)` (la cuenta puede faltar en un gasto con tarjeta).
- añadir `leftOuterJoin(credits, credits.id == transactions.creditId)` y un alias
  `leftOuterJoin(toCredits, toCredits.id == transactions.toCreditId)` (como `_toAccounts`).
- el filtro de archivado pasa a tolerar null: `transactions.accountId.isNull() | accounts.archived.equals(false)`
  (un movimiento con tarjeta no se filtra por cuenta archivada). Revisar también `watchRecent`.
- `_mapRows` debe leer también `credit`/`toCredit`.

---

## 4. `TransactionView` (transaction_view.dart)

- `account` pasa de `Account` a **`Account?`**.
- añadir `final Credit? credit;` (tarjeta que carga el gasto) y `final Credit? toCredit;` (tarjeta pagada).
- Todos los consumidores de `view.account` (hoy asumen no-null) deben tolerar null y, si es null,
  usar `view.credit` para mostrar "Visa (tarjeta)".

---

## 5. Lectores a actualizar (tolerar accountId null / lado-tarjeta)

- **`MonthSummary.fromViews`** (month_summary.dart): ✅ ya cuenta por `type` — un gasto con tarjeta
  cuenta solo. **Sin cambios** (verificar).
- **Presupuestos** `_spentByCategory` (budget_providers.dart:76-85): cuenta `expense` por `categoryId`
  — el gasto con tarjeta tiene categoría → cuenta. **Sin cambios** (verificar que no exige accountId).
- **Reportes** `expenseBreakdown` (category_breakdown.dart) y `computeBucketReport`
  (bucket_breakdown.dart): cuentan `expense` por categoría/cubo, y el cubo "ahorro" usa `toAccount`.
  Un **pago de tarjeta** es `transfer` con `toCreditId` (toAccount null) → NO entra como ahorro ni
  como gasto. **Verificar** que nada asume account no-null.
- **Vista de movimientos / recientes** (transaction list tiles, dashboard recent): mostrar el lado
  tarjeta cuando `account == null` ("Visa", ícono de tarjeta).
- **Export** CSV/JSON (`backup_service`): manejar accountId null + credit (columna de cuenta debe
  poder decir la tarjeta).
- **`transaction_entry_sheet`** (edición): poder editar/mostrar un movimiento de tarjeta.

---

## 6. Repositorio (`transaction_repository.dart`)

- `_applyDelta(accountId, delta)` (225-276) hoy invierte el signo para `tarjetaCredito`. Tras unify,
  **ninguna cuenta es tarjeta** → quitar esa inversión (queda solo `balance += delta`).
- **nuevo** `_applyCreditDelta(creditId, debtDelta)`: `currentBalance += debtDelta` (debtDelta>0 sube
  deuda). Capear ≥0 y marcar `isPaid`/`settledAt` si llega a 0 (como `registerPayment`).
- `_applyMovement` ramifica por lado:
  - expense con accountId → `_applyDelta(accountId, -amount)`.
  - **expense con creditId** → `_applyCreditDelta(creditId, +amount)`.
  - income con accountId → `_applyDelta(accountId, +amount)`.
  - transfer accountId→toAccountId → como hoy.
  - **transfer accountId→toCreditId** (pago de tarjeta) → `_applyDelta(accountId, -amount)` +
    `_applyCreditDelta(toCreditId, -amount)`.
- `createTransaction`/`createTransfer`/edición/borrado: aceptar y revertir el lado-tarjeta
  (revertir = aplicar el delta opuesto, igual que con cuentas). **Todo dentro de `_db.transaction`**.
- **`registerPayment`** (credit_repository.dart:156-175): reemplazar su uso por un `transfer`
  (accountId→toCreditId) creado vía `TransactionRepository`, para que el abono **deje movimiento** y
  registre **de qué cuenta** salió (cierra S11). La pantalla de Deudas "Registrar abono" pide cuenta
  origen + monto → crea ese transfer.

---

## 7. "Tu dinero" + cuentas + Deudas (UI)

- **`totalBalanceProvider`** (account_providers.dart:32-37): `Σ signedBalance(cuentas) − Σ
  Credit.currentBalance` (créditos activos, `isPaid=false`). Observa `creditsProvider` además de
  `accountsProvider`.
- **`signedBalance`** (account_format.dart:47-50): ya no habrá cuentas tarjeta; la rama
  `tarjetaCredito` queda inofensiva (se puede dejar o limpiar).
- **`account_form_sheet`**: quitar `tarjetaCredito` del dropdown de tipo (220-231) y la lógica de
  "frontera de tarjeta" (81-117). Las cuentas nuevas nunca son tarjeta.
- **`transaction_entry_sheet`**: en un **gasto**, el selector de "cuenta" pasa a "pagar con / cargar
  a" e incluye **cuentas + tarjetas** (las tarjetas = `creditId`). En **transferencia**, el destino
  puede ser una **tarjeta** (pago) → `toCreditId`. Reusar el toggle existente "¿es cuenta mía?".
- **Deudas "Registrar abono"** (debts_screen): pide cuenta origen → crea el transfer (ver §6).
- **`AccountType.tarjetaCredito`**: dejar el valor en el enum (textEnum; quitarlo rompería datos
  viejos) pero **retirarlo de la creación** y de los selectores; los reportes/saldo ya no lo verán.

---

## 8. Orden sugerido de sub-pasos (cada uno: analyze+test, commit; review adversarial al final)

1. **Esquema + migración 2a** (recrear Transactions: accountId nullable + creditId/toCreditId) +
   build_runner + test de migración. App sigue igual (columnas sin uso).
2. **Joins + TransactionView + lectores** (§3, §4, §5): tolerar accountId null + leer credit/toCredit.
   App sigue funcionando para flujos sin tarjeta. Tests de repo (lecturas con credit).
3. **Repo: lado-tarjeta** (§6): crear/editar/borrar gasto-con-tarjeta y pago-de-tarjeta, atómico.
   Tests unitarios fuertes (saldo cuenta + deuda credit, reversa al editar/borrar).
4. **UI de captura** (§7 transaction_entry_sheet): comprar con tarjeta + pagar tarjeta.
5. **"Tu dinero" + migración 2b + retirar tarjetaCredito** (§7, §2b): EN EL MISMO commit, para no
   doble-contar (mientras existan cuentas-tarjeta Y se sumen créditos). Deudas "abono" → transfer.
6. **Limpieza + emulador** (drive: comprar con tarjeta, pagar, ver "Tu dinero", utilización) + review
   adversarial multi-agente de todo el diff de la etapa.

---

## 9. Riesgos / decisiones abiertas

- **`TableMigration` de Drift** para accountId nullable: verificar API con Context7 (lo más frágil).
- **`onDelete` de `creditId`**: si se borra una tarjeta con movimientos, ¿qué pasa con sus gastos?
  Recomendado: **no borrar** tarjetas con movimientos (archivar/`isPaid`), y `creditId` con
  `RESTRICT` (o `SetNull`, pero deja gastos huérfanos sin cuenta ni tarjeta). **Decidir antes de 3.**
- **Tasa/cupo faltantes** al migrar cuentas-tarjeta → Credit: usar default + invitar a completar.
- **Doble registro** (tarjeta como cuenta Y como Credit): no auto-fusionar; documentar.
- No exponer **patrimonio neto** (Etapa 4) hasta que 5 esté hecho y verificado.

---

## 10. Contexto de archivos clave (del mapeo, para no re-investigar)

- Esquema tarjeta-cuenta: `accounts_table.dart` (`AccountType.tarjetaCredito`), `signedBalance`
  `account_format.dart:33-50`, `_applyDelta` invierte signo `transaction_repository.dart:263-275`.
- "Tu dinero": `totalBalanceProvider` `account_providers.dart:32-37` (solo cuentas, no credits).
- Tabla `Credits`: `credits_table.dart:27-91` (sin `linkedAccountId`; ya tiene cupo/corte/pago/mín.).
- Pago opaco: `registerPayment` `credit_repository.dart:156-175` (no toca cuenta, no crea movimiento).
- Motor de deudas: `planDebtsProvider`/`dtiStatusProvider`/`debtSummaryProvider`
  `debt_providers.dart:246-296` (operan sobre `Credit`, no sobre cuentas).
- Joins de lectura: `transaction_repository.dart:26-39` (innerJoin accounts ← el linchpin).
- `TransactionView`: `transaction_view.dart` (account no-null hoy).
- Resumen del mes: `MonthSummary.fromViews` `month_summary.dart:23-37` (cuenta por type ✅).
- Captura: `transaction_entry_sheet.dart` (dropdowns de cuenta 358-385, toggle "¿es cuenta mía?").
- Form de cuenta: `account_form_sheet.dart` (tipo 220-231, frontera tarjeta 81-117).
- Etapa 1 ya hecha: `credit_utilization.dart` + barra en `credit_tile.dart`.
