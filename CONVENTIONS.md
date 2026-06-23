# CONVENTIONS — GUACA

Convenciones concretas. Escribe código que **se lea como el de alrededor**.

## Dinero
- Siempre `int` de pesos colombianos dentro de `Money` (`core/money/money.dart`). Nunca `double`.
- Parseo de input: **`Money.tryParse`** (no regex propios). Validación de campos: `validateMoney(...)`.
- Formato: `Money.format()` → `$1.200.000`; negativos con el guion tipográfico **U+2212** (`−`), no `-`.
- Campos de dinero en formularios: `ThousandsSeparatorInputFormatter` (agrupa miles al teclear) y
  `groupThousands(int)` para precargar en modo edición.

## Drift / datos
- Una `Table` por archivo en `core/database/tables/`, clase en **plural** (`RecurringRules`), enum de
  dominio con docstring **encima** de la clase, en el mismo archivo.
- **Enums como `textEnum<X>()`** (texto, no índice): así agregar un valor no corre el orden ni rompe datos.
- **Fechas** como `DateTimeColumn` (`dateTime()`); en SQLite se guardan como entero epoch (no hay
  `build.yaml`). Trabaja con `DateTime` y compara en Dart o con la API de Drift (`isSmallerOrEqualValue`).
- `id` = `integer().autoIncrement()` (ya es PK; no declares `primaryKey` además, salvo PK compuesta).
- Timestamps: `createdAt`/`updatedAt` con `withDefault(currentDateAndTime)`.
- Companion para insertar/actualizar; opcionales con `Value(...)`.
- Migración nueva: ver ARCHITECTURE §5. **Correr build_runner y commitear el `.g.dart`.**

## Riverpod / providers
- Nombres: `xRepositoryProvider`, `monthXProvider` / `dueXProvider`, `xServiceProvider`.
- Repos y servicios = `Provider` simple (viven toda la app). Lecturas por periodo = `.autoDispose.family`.
- En providers, encadena con `ref.watch(...)`; no instancies repos a mano.

## UI
- **Form sheets:** `ConsumerStatefulWidget` con `static show(context, {X? x})`
  (`showModalBottomSheet(isScrollControlled: true, showDragHandle: true)`). `GlobalKey<FormState>`,
  controllers **creados en `initState` y liberados en `dispose`** (NUNCA `dispose` manual tras cerrar un
  diálogo: corrompe el árbol). Flag `_saving`, `try/catch` + `SnackBar`, `if (mounted) Navigator.pop()`.
- **Pantallas full-screen:** `static open(context)` con `Navigator.push`. No registres en go_router.
- **Dropdowns de cuenta:** **sanea** el id con el patrón `_resolveAccountId` (si la cuenta fue
  archivada/borrada, cae a una válida) para no romper el `DropdownButtonFormField`.
- **Archivar, no borrar:** cuentas y categorías se **archivan** (reversible); las lecturas excluyen lo
  archivado. No introduzcas borrados destructivos sin pensarlo.
- **Accesibilidad:** semáforos con `colorFor(brightness)` (color + icono + texto, contraste AA en oscuro).
  Gráficos `fl_chart` envueltos en `Semantics` con las cifras en texto.
- **Fechas en copy:** `MaterialLocalizations.of(context).formatMonthYear / formatMediumDate`
  (rinde "junio de 2026"), no `DateFormat` capitalizado.
- **No movimientos en el futuro:** el date picker de movimientos topa en hoy (las recurrencias sí pueden
  tener fechas futuras).

## Tutorial (regla del proyecto)
- **Toda feature relevante que toque la UI principal DEBE reflejarse en el tour de bienvenida**
  (`core/tutorial/`). La `GlobalKey` vive en `TutorialKeys` (estable entre rebuilds), se ata con `key:`
  al widget del Inicio y se añade un `_Step`. El conteo "X de N" se deriva de `steps.length` (no hay
  constante que tocar).

## Git / proceso
- **No corras `dart format` sobre carpetas con código de fases previas** (reformatea todo y ensucia el
  diff). Formatea solo archivos nuevos.
- Cambios grandes: implementar → `flutter analyze` limpio → `flutter test` verde → **revisión adversarial
  multi-agente** del diff → arreglar confirmados → `flutter build apk --debug` → commit (incluido el
  `.g.dart`). Commits temáticos en español.
- Verificación visual real: skill **`drive-guaca`** (no `adb input tap` a ciegas).
