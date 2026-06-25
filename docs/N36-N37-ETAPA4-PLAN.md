# N36/N37 — Etapa 4: Patrimonio neto en el tiempo (plan)

> **Estado:** 🚧 EN CURSO (2026-06-24). Desbloqueada por las etapas 1–3 (ahora "Tu
> dinero" es un número honesto: activos − deudas − pendiente de cuotas). Cierra N36/N37.
> Decisión del fundador: **Opción A — snapshot mensual exacto** (no reconstrucción).

## La decisión (Opción A)

El patrimonio histórico **no se puede reconstruir exacto** desde los movimientos: la
app tiene **ediciones manuales de saldo** (sin registro), **saldos de apertura** de
cuentas/tarjetas (no son movimientos) y el **split capital/interés de las cuotas**.
Por eso se guarda un **snapshot mensual exacto** del patrimonio real:

- Una tabla `NetWorthSnapshots` con **un registro por mes** (`month` único).
- Al cargar la app se hace **upsert del mes en curso** con el patrimonio actual
  (`totalBalanceOf`). El mes en curso queda "vivo" (se actualiza con cada cambio);
  los meses pasados quedan congelados en su último valor.
- El gráfico (LineChart en Reportes) muestra los snapshots de los últimos N meses.
  **Empieza con pocos puntos y crece** un punto por mes. (El demo del emulador
  siembra varios meses para mostrar la curva.)

## Piezas

1. **Esquema v13 → v14**: tabla `NetWorthSnapshots(id, month único, netWorth, capturedAt)`.
   Migración aditiva (`createTable`). Test de migración.
2. **`NetWorthRepository`**: `recordSnapshot(month, netWorth)` (upsert por `month`);
   `watchRecentSnapshots(months)` (cronológico). Test de upsert idempotente.
3. **`recordableNetWorthProvider`** (`int?`): el patrimonio **solo cuando** accounts +
   credits + planes ya cargaron (evita grabar un 0 transitorio); reusa `totalBalanceOf`.
4. **Hook de grabación** en `HomeShell` (siempre vivo): `ref.listen(recordableNetWorthProvider,
   …)` → al cambiar y no-nulo, `recordSnapshot(mesActual, valor)`. Idempotente por el upsert.
5. **`NetWorthCard`** (Reportes): LineChart del patrimonio mes a mes; **maneja patrimonio
   negativo** (minY < 0); encabezado con el valor de hoy y el delta del mes; estado vacío
   amistoso si hay < 2 puntos ("tu patrimonio se irá dibujando mes a mes").
6. **Tutorial**: el paso de Reportes menciona el patrimonio en el tiempo.
7. **Demo + emulador + review adversarial** (workflow) + commit.

## Riesgos / cuidados

- **No grabar un 0 transitorio**: solo grabar cuando las fuentes tienen `hasValue`
  (de ahí `recordableNetWorthProvider`).
- **Patrimonio negativo** (deudas > activos): el gráfico debe pintar bajo 0.
- **Editar un mes pasado** (un movimiento viejo) no actualiza su snapshot congelado:
  inexactitud menor aceptable para un gráfico de tendencia (documentar).
- **Cambio de mes** con la app abierta: el `month` se evalúa al grabar (`DateTime(now…)`),
  así el rollover cae en el mes nuevo solito.
