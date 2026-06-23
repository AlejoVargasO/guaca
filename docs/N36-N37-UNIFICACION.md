# N36/N37 — Unificación tarjeta-cuenta ↔ Credit (Oleada 2, decisión nº1)

> **Estado:** decidido (2026-06-23). Opción **(a) UNIFICAR**, confirmada con el fundador.
> **Origen:** la frontera N36/N37 documentada en `account_format.dart` y `CONCERNS.md`; ROADMAP §4.

## La decisión

Una tarjeta de crédito **no es plata: es una deuda con un cupo**. Por eso vive **solo como
`Credit`**, nunca como `Account(tarjetaCredito)`. Modelo mental acordado:

- **Cupo** (p. ej. $1.000.000) = permiso para endeudarse, **no** es dinero del usuario.
- **Sin usar** → deuda $0, no afecta "Tu dinero".
- **Comprar con la tarjeta** = un **gasto** (con su categoría, así cuenta en presupuestos y
  cubos 50/30/20) que **sube la deuda** de la tarjeta y baja el cupo disponible.
- **Pagar la tarjeta** = un **abono desde una cuenta** (baja el banco y baja la deuda; deja
  movimiento, no infla el flujo del mes).
- **Compra a cuotas con interés** → cuota + interés mensual (lo calcula el motor de deudas).
- **Compra a MSI (sin intereses)** → baja el cupo por el total, sube la deuda a 0%, cuota fija
  mensual; "pagar el total del extracto" **no** liquida el diferido. (Etapa 3.)

### Estado objetivo del modelo

- **`Credit`** (type=creditCard) ya tiene: `creditLimit` (cupo), `currentBalance` (deuda),
  `tasaEa`, `cutDay`, `paymentDueDay`, pago mínimo, `modality`. Es la única representación de la
  tarjeta.
- **`AccountType.tarjetaCredito`** se **retira** de la creación de cuentas. Las cuentas-tarjeta
  existentes se **migran** a `Credit`.
- **`Transaction`** (Etapa 2): `accountId` pasa a **nullable**; se añaden `creditId` y
  `toCreditId` (FK nullable a `Credits`). Formas válidas:
  | Movimiento | from | to | efecto |
  |---|---|---|---|
  | Ingreso | accountId | — | cuenta + |
  | Gasto desde cuenta | accountId | — | cuenta − |
  | **Gasto con tarjeta** | creditId | — | `Credit.currentBalance` + (cuenta como gasto con categoría) |
  | Transferencia propia | accountId | toAccountId | origen −, destino + |
  | **Pago de tarjeta** | accountId | toCreditId | banco −, `Credit.currentBalance` − (no infla flujo) |
- **"Tu dinero"** = Σ `signedBalance(cuentas)` − Σ `Credit.currentBalance` (un solo número honesto).

## Plan por etapas (cada una: implementar → analyze/test → review adversarial → APK → emulador → commit)

1. **Salud de la tarjeta-deuda** *(aditivo, sin migración, bajo riesgo)* — cupo disponible,
   **% de utilización** con semáforo (<30% / 30–50% / >50%, aviso pro-Datacrédito), y **fecha de
   corte vs. límite de pago** ("corta el 15, paga antes del 5 para no pagar intereses"). Refuerza el
   modelo "tarjeta = deuda con cupo". (ROADMAP Tema E.)
2. **El corazón de la unificación** — modelo de `Transaction` con tarjeta (`creditId`/`toCreditId`,
   `accountId` nullable) + repositorio que ajusta `Credit.currentBalance` + flujos de UI
   "comprar con la tarjeta" y "pagar la tarjeta desde una cuenta" + **"Tu dinero" incluye deudas** +
   **retirar `AccountType.tarjetaCredito`** + **migración** de cuentas-tarjeta existentes → `Credit`
   (reasignando sus movimientos). El abono a un `Credit` registra la cuenta de origen y deja
   movimiento (cierra S11).
3. **MSI / compra diferida** — entidad de compra a cuotas (con/sin interés) sobre la tarjeta-deuda;
   el motor genera la cuota del mes; el cupo se descuenta por el total. (ROADMAP Tema B / S3.)
4. **Patrimonio neto en el tiempo** *(desbloqueado por 1–3)* — snapshot mensual + gráfico.

## Riesgos / cuidados

- **Migración con datos:** la app aún **no está publicada** (sin usuarios en producción) → el
  momento más barato para el cambio limpio. Aun así, la migración de cuentas-tarjeta debe preservar
  el historial (reasignar `Transaction.accountId` → `creditId`, no borrar).
- **`Transaction.accountId` nullable** toca muchos lectores (joins, `MonthSummary`, presupuestos,
  reportes, export): hay que tolerar null en todos. Es la parte más extensa de la Etapa 2.
- No exponer **patrimonio neto** hasta cerrar 1–2 (hoy doble conteo).
