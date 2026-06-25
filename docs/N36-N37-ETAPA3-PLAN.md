# N36/N37 — Etapa 3: MSI / compra diferida (plan de ejecución)

> **Estado:** ✅ **COMPLETA Y VERIFICADA** (2026-06-24), 6 sub-pasos commiteados a `main`
> (`bcacab7` esquema v13 · `0ad6fad` dominio · `4723c92` repo+lecturas+fixes review-1 ·
> `5ba975f` UI · `ea24daf` fixes review-2 UI + demo + emulador). Esquema en **v13**.
> **261 tests**, analyze limpio, **emulador OK** (flutter drive: registrar cuota → 1/12;
> cupo y "Tu dinero" descuentan el pendiente; al pagar, el cupo se libera).
> **Dos reviews adversariales multi-agente** (repo y UI, 24 agentes c/u, doble verificación):
> 12 hallazgos confirmados, todos arreglados. El recordatorio por plan (notificación OS) se
> dejó como mejora futura: el avance es manual al pagar y la UI muestra la "próxima cuota"
> (recordatorio in-app). **Decisión de diseño:** la captura vive en Deudas (flujo dedicado),
> no como toggle en la hoja genérica de movimientos. El texto que sigue es el plan original.
>
> Decisión del fundador: **Modelo C** (la cuota
> cuenta cada mes como flujo de caja, con recordatorios). Cuota de manejo → etapa aparte.
> Lee `docs/N36-N37-UNIFICACION.md` (la decisión y el modelo de la unificación) y
> `docs/N36-N37-ETAPA2-PLAN.md` (el corazón ya implementado: `creditId`/`toCreditId`,
> `_applyCreditDelta`, "Tu dinero" = activos − deudas). Esquema actual: **v12**.

---

## 0. La decisión (Modelo C, elegida por el fundador)

Una **compra a cuotas** (MSI sin interés, o diferida con interés) sobre una tarjeta
de crédito es **un mini-préstamo dentro de la tarjeta**. Ejemplo guía: Nevera
$1.200.000 a **12 MSI (0%)**, cuota $100.000/mes.

**Comportamiento acordado (Modelo C):**

- **Comprar a cuotas** crea un **plan aparte** dentro de la tarjeta. **NO** toca el
  saldo rotativo (`Credit.currentBalance`). Efecto inmediato:
  - **Cupo disponible** baja por el **total** ($1.200.000).
  - **"Tu dinero" (patrimonio)** baja por el **total** (deuda 0% en MSI, o con interés).
  - **Presupuesto del mes**: sin cambio en la compra; la **cuota** cuenta cuando se paga.
- **Cada cuota** es un **gasto categorizado desde una cuenta** que **además avanza el
  plan**. Una sola transacción con doble efecto:
  - baja el banco por la cuota,
  - baja el **pendiente** del plan (una cuota más pagada),
  - **cuenta como gasto del mes** en presupuesto / cubos 50/30/20 / reportes (es un
    `expense` con su categoría).
- **Recordatorio** por plan (reúso de la infra de Oleada 1). El avance es **manual al
  pagar**: auto-registrar la cuota sin un pago real haría crecer "Tu dinero" de la nada
  (la deuda baja sin que salga plata) → **deshonesto**. La cuota debe bajar contra un
  pago real.

### Por qué es honesto (contabilidad verificada)

- **Compra:** patrimonio −principal (se crea el pasivo; no rastreamos el activo nevera).
- **Pago de una cuota (MSI 0%):** banco −cuota; pendiente −cuota (todo es capital) →
  **patrimonio neto sin cambio** (pagar deuda no cambia patrimonio). ✓
- **Pago de una cuota (con interés):** banco −cuota; pendiente −**capital** del mes →
  **patrimonio −interés** (el interés es costo real). ✓
- **Total de vida:** principal (en la compra) + intereses (a lo largo de los pagos) =
  principal + interés. ✓ MSI → exactamente principal, sin interés.
- **Presupuesto:** solo las cuotas cuentan (la compra completa nunca creó un gasto →
  cero doble conteo). A lo largo de N meses se cuenta el principal+interés en flujo de
  caja, que es un **libro distinto** del patrimonio (no es doble conteo).

---

## 1. Esquema objetivo

### 1a. Tabla nueva `InstallmentPurchases` (compra a cuotas)

`lib/core/database/tables/installment_purchases_table.dart`. Hija de un `Credit`:

| Campo | Tipo | Notas |
|---|---|---|
| `id` | int autoIncrement | |
| `creditId` | int **NOT NULL** `references(Credits, #id)` `@ReferenceName('installmentPurchases')` | RESTRICT: no se borra una tarjeta con planes (se archiva). |
| `description` | text(1..60) | "Nevera". |
| `categoryId` | int nullable `references(Categories, #id)` | Categoría de las cuotas (para presupuesto/cubos). |
| `principal` | int | Monto total, pesos. |
| `installments` | int | N cuotas. |
| `installmentsPaid` | int default 0 | Cuotas ya pagadas (avanza con cada pago). |
| `tasaEa` | real default 0 | **0 = MSI**; >0 = diferida con interés (E.A. como fracción). |
| `purchaseDate` | dateTime | Para la previsión de "próxima cuota". |
| `isSettled` | bool default false | Pagadas las N cuotas → saldado (no cuenta en pendiente). |
| `settledAt` | dateTime nullable | |
| `createdAt`/`updatedAt` | dateTime | |

> **MSI vs interés** se deriva de `tasaEa == 0.0` (comparación exacta, el valor lo
> escribe la app). No hace falta enum aparte.

### 1b. `Transactions.installmentPurchaseId` (nuevo, nullable)

```dart
@ReferenceName('installmentPayments')
IntColumn get installmentPurchaseId => integer()
    .nullable()
    .references(InstallmentPurchases, #id, onDelete: KeyAction.setNull)();
```

`SetNull` al borrar el plan: las cuotas ya registradas quedan como gastos
categorizados normales (se conserva el historial), igual que `toCreditId`.

**Forma válida nueva (la cuota):** `type=expense`, `accountId=banco` (lado cuenta),
`categoryId` (de la cuota), `installmentPurchaseId=plan`, `creditId=NULL`. Cumple la
invariante `_requireExactlyOneSide(accountId, creditId)` (lado = cuenta); el
`installmentPurchaseId` es una etiqueta **ortogonal** que añade el avance del plan.

### 1c. Migración v12 → v13 (la fácil: `createTable` + `addColumn`)

A diferencia de v11→v12 (que recreó `Transactions` para volver `accountId` nullable),
aquí **solo añadimos** una tabla y una columna nullable → SQLite permite
`ALTER TABLE ADD COLUMN` directo (probado en este repo: `to_account_id` v7→v8,
`recipient_name`/`bucket`). Patrón existente:

```dart
if (from < 13) {
  await m.createTable(installmentPurchases);
  await _addColumnIfMissing(
      m, transactions, 'installment_purchase_id', transactions.installmentPurchaseId);
}
```

`createTable` es seguro (una instalación < v13 nunca tiene la tabla); `_addColumnIfMissing`
hace el `ADD COLUMN` idempotente (igual que las demás columnas nullable). Las FKs están
apagadas durante la migración. **Test** de migración v12→v13 (patrón `migration_test.dart`):
datos viejos sobreviven con `installment_purchase_id` NULL; se puede insertar un plan +
una cuota.

---

## 2. Dominio (`lib/features/debts/domain/installment_plan.dart`, puro)

Reusa el motor de amortización (`buildFrenchPlan`/`frenchInstallment`,
`eaToMonthly`), que ya maneja `monthlyRate == 0` (reparte capital, la última cuota
absorbe el residuo). **Una sola fuente de verdad** para MSI y con interés.

- `Money installmentAmount(p)` = `frenchInstallment(principal, eaToMonthly(tasaEa), installments)`
  (cuota fija "nominal"; MSI → `round(principal/N)`).
- `Money nextInstallmentAmount(p)` = pago de la **próxima** fila del calendario =
  `buildFrenchPlan(...).schedule[installmentsPaid].payment` (la **última** difiere por
  el residuo). 0 si ya está completo. **Es el monto que la UI cobra al "Registrar cuota".**
- `Money remainingBalance(p)` = saldo tras `installmentsPaid` cuotas =
  `installmentsPaid == 0 ? principal : schedule[installmentsPaid-1].balance`; 0 si completo.
- `int installmentsRemaining(p)` = `installments - installmentsPaid`.
- `bool isComplete(p)` = `installmentsPaid >= installments`.
- `DateTime nextDueDate(p)` = `purchaseDate + installmentsPaid meses` (aprox, para
  mostrar/recordar). 

**Golden tests:** MSI 1.200.000/12 → cuota 100.000, pendiente tras 3 = 900.000, tras
12 = 0; con interés → cuota francesa, Σcapital = principal, Σpago = principal+interés;
borde de la última cuota (residuo).

---

## 3. Repositorio

### 3a. `InstallmentRepository` (`lib/features/debts/data/installment_repository.dart`)

- `createPlan({creditId, description, categoryId, principal, installments, tasaEa, purchaseDate})`
  → inserta el plan (`installmentsPaid=0`). **No** crea transacción, **no** toca
  `currentBalance` (el pendiente se deriva del plan).
- `updatePlan(...)` — editar descripción/categoría/tasa/plazo. **Restricción:** no
  cambiar `principal`/`installments` si ya hay cuotas pagadas (rompería el calendario);
  validar en repo.
- `deletePlan(id)` — borra el plan. Sus cuotas registradas quedan con
  `installmentPurchaseId` NULL (SetNull) = gastos normales (historial). Documentar: al
  borrar un plan con pendiente > 0, ese pendiente desaparece de "Tu dinero" (sube el
  patrimonio, como si se condonara) — acción deliberada del usuario.
- `watchPlansForCredit(creditId)` / `watchActivePlans()` (isSettled=false) — streams.

### 3b. `TransactionRepository` (la cuota con doble efecto)

- Añadir `int? installmentPurchaseId` a `createTransaction`, `updateTransaction`,
  `deleteTransaction` y a `_applyMovement` (firma).
- **nuevo** `_applyInstallmentDelta(planId, installmentsDelta)`: ajusta
  `installmentsPaid += installmentsDelta`; **rechaza** (ArgumentError → rollback
  atómico) si queda `< 0` o `> installments` (defensa en datos, como el guard de
  `_applyCreditDelta`); marca `isSettled`/`settledAt` al llegar a N; reactiva si baja.
- En `_applyMovement`, rama `expense` con `accountId` **y** `installmentPurchaseId`:
  - sigue haciendo `_applyDelta(accountId, delta)` (baja el banco), **y además**
  - `_applyInstallmentDelta(installmentPurchaseId, sign)` (+1 al aplicar, −1 al revertir).
  - El `creditId` es NULL (la cuota no es "gasto con tarjeta"); el plan ya descontó el
    cupo desde su pendiente.
- **Reversa exacta** en editar/borrar: el `installmentPurchaseId` viejo se revierte con
  `sign=-1` (la cuota "vuelve"); el nuevo se aplica con `sign=1`. Todo en `_db.transaction`.
- `CreditRepository.deleteCredit`: además de la verificación de movimientos, **rechazar**
  si la tarjeta tiene planes (`StateError` amistoso) — o confiar en el RESTRICT del FK
  (mejor el chequeo explícito con mensaje claro).

**Tests unitarios fuertes:** crear plan no mueve saldo ni deuda; registrar cuota baja
banco + avanza plan; pendiente y cupo cuadran; reversa al editar/borrar la cuota;
rechazo de cuota > N; rechazo de borrar tarjeta con plan.

---

## 4. Lecturas / providers

- **`installmentPurchasesProvider`** (stream de planes activos) en `debt_providers.dart`.
- **`totalBalanceProvider`** (account_providers.dart): resta también **Σ
  `remainingBalance(plan)`** de los planes activos (además de Σ `currentBalance`).
  Observa `installmentPurchasesProvider`.
- **Cupo / utilización** (Etapa 1, `credit_utilization.dart`): la deuda efectiva de la
  tarjeta para cupo/semáforo = `currentBalance + Σ remaining(planes de esa tarjeta)`.
  Añadir un parámetro `installmentDebt` (default 0) a `availableCupo`/`cupoUtilization`
  y pasarlo desde `credit_tile`.
- **`planDebtsProvider`** (el simulador): descomponer cada tarjeta activa en
  - el **rotativo** (`planDebtFromCredit(c)`, solo si `currentBalance > 0`), y
  - **un `PlanDebt` por plan** activo: `planDebtFromInstallment(p)` con
    `key:'installment:${p.id}'`, `balance: remaining`, `monthlyRate: eaToMonthly(tasaEa)`
    (0 en MSI), `minSpec: FixedInstallmentMin(nextInstallmentAmount(p).pesos)`.
  Así el **DTI** suma las cuotas (correcto) y `debtSummary.totalOwed` incluye el
  pendiente → cuadra con "Tu dinero". El simulador ya tolera 0% con `FixedInstallmentMin`.
- **Reportes/presupuestos/cubos/MonthSummary**: **sin cambios** — la cuota es un
  `expense` categorizado y ya cuentan por `type`/`categoryId`. (Verificar que nada
  asuma que un `expense` con `accountId` no lleva `installmentPurchaseId`.)

---

## 5. UI

- **Capturar "comprar a cuotas"** (`transaction_entry_sheet`): al elegir pagar con una
  **tarjeta** en un gasto, ofrecer un toggle **"¿a cuotas?"**. Si sí: nº de cuotas,
  **MSI (0%) o con interés** (tasa E.A.), categoría, descripción. Crea un **plan** (no
  un `expense`). (El gasto-con-tarjeta de Etapa 2 sigue para compras de un solo pago.)
- **Sección "Compras a cuotas"** en `credit_tile`: por plan → descripción, cuota,
  **progreso k/N**, pendiente, **próxima cuota** (monto + fecha) y botón **"Registrar
  cuota"** (pide cuenta origen; el monto = `nextInstallmentAmount`, bloqueado). La
  utilización del cupo ya incluye los planes (§4).
- **Recordatorio** por plan (reúso `PaymentReminderService`): próxima cuota. Robusto
  (try/catch por agendado, como Oleada 1).
- **Tutorial**: paso nuevo "compras a cuotas / MSI" (regla features↔tutorial,
  `[[feedback-tutorial-features]]`).

---

## 6. Orden de sub-pasos (cada uno: analyze + test + commit; review adversarial al final)

1. **Esquema + migración v13** (tabla + columna) + build_runner + test de migración.
2. **Dominio** `installment_plan.dart` + golden tests.
3. **Repo**: `InstallmentRepository` + cuota con doble efecto en `TransactionRepository`
   + guard de `deleteCredit` + tests unitarios.
4. **Lecturas/providers**: net worth, cupo, `planDebtsProvider`, DTI, summary + tests.
5. **UI**: captura a cuotas + sección en `credit_tile` + recordatorio + tutorial.
6. **Demo + emulador** (drive: comprar a cuotas, registrar cuota, ver cupo/"Tu dinero")
   + **review adversarial multi-agente** (integridad del dinero / migración / lecturas /
   UI) + arreglos + commit final.

---

## 7. Riesgos / decisiones

- **Monto de la cuota bloqueado** a `nextInstallmentAmount` (incluye el residuo de la
  última). Si el usuario pudiera pagar un monto arbitrario, el avance de "1 cuota" no
  cuadraría con el banco. Para MVP: una cuota por pago, monto fijo.
- **Editar principal/plazo con cuotas pagadas**: prohibido (rompe el calendario).
- **Borrar un plan con pendiente**: sube el patrimonio (deuda condonada). Acción
  deliberada; documentar en la UI (confirmación).
- **`deleteCredit` con planes**: rechazar (archivar la tarjeta). FK RESTRICT como red.
- **Doble efecto de la cuota**: es la única transacción que toca DOS entidades por un
  lado "cuenta" (banco + plan). El review adversarial debe enfocarse aquí (reversa).
- **No** modela aún: cuota de manejo (etapa aparte), avance de efectivo a cuotas,
  refinanciar/abonar a capital de una cuota (pagar de más). MVP = pagar la cuota.
