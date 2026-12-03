# 🥑 GUACA

**Finanzas personales para Colombia — local-first, offline y sin recopilar datos.**

GUACA te ayuda a saber cuánta plata tienes de verdad, cuánto debes y hacia dónde va tu dinero.
Está pensada para la realidad colombiana: tarjetas de crédito con cupo y compras a cuotas,
tasa de usura, CDTs y las suscripciones que se olvidan pero siguen cobrando.

> **Estado:** `v1.0.0+6` · Android · en **prueba cerrada en Google Play** · esquema de BD **v19** · 458 tests

---

## ✨ Qué hace

| Área | Funciones |
|---|---|
| **Tu dinero** | Cuentas (ahorros, corriente, efectivo, billeteras, **CDT**) con rentabilidad E.A. proyectada; héroe "Tu dinero" = cuentas − deudas = **patrimonio neto** |
| **Movimientos** | Gastos, ingresos y **transferencias** entre cuentas; pagos a terceros; categorías |
| **Tarjetas de crédito** | Deuda con cupo y utilización (semáforo), **compras a cuotas / MSI**, cuota de manejo, pagos con desglose capital/interés |
| **Deudas** | Préstamos formales e informales, amortización, plan **bola de nieve vs. avalancha** y fecha "libre de deudas" |
| **Pagos fijos** | Motor de **recurrencias** (desde cuenta o tarjeta) + **recordatorios** programados (hora de Bogotá) |
| **Presupuesto** | Presupuestos por categoría con alertas, regla **50/30/20** (o 70/20/10) |
| **Inteligencia** | Fondo de emergencia autocalculado, **metas** de ahorro, detector de **suscripciones zombie**, patrimonio en el tiempo |
| **Privacidad y seguridad** | Bloqueo con **huella/PIN**, respaldo y restauración JSON, exportar CSV, informe de diagnóstico **local** (solo sale si tú lo envías) |
| **Guía** | Tour de bienvenida interactivo sobre la UI real + checklist "Primeros pasos" |

---

## 🏗️ Arquitectura

GUACA es **local-first**: una única base SQLite (Drift) en el teléfono es la fuente de verdad.
No hay backend ni red en el camino crítico — la única conexión opcional (apagada por defecto)
consulta la tasa de usura publicada por la Superfinanciera en datos.gov.co.

```mermaid
flowchart TB
    subgraph UI["🖥️ Presentación (Flutter + Material 3)"]
        direction LR
        Shell["HomeShell<br/>5 pestañas: Inicio · Movimientos ·<br/>Deudas · Presupuesto · Cuentas"]
        Screens["Pantallas full-screen<br/>Reportes · Ajustes · Pagos fijos · Metas"]
        Sheets["Bottom sheets<br/>formularios"]
    end

    subgraph STATE["⚙️ Estado (Riverpod 3, sin codegen)"]
        direction LR
        SP["StreamProviders<br/>(por mes)"]
        DP["Providers derivados<br/>(combinan AsyncValue)"]
        Clock["todayProvider ·<br/>currentMonthProvider"]
    end

    subgraph DOMAIN["🧮 Dominio (Dart puro, testeable)"]
        direction LR
        Fin["Tasas E.A.↔mensual<br/>amortización · usura"]
        Rules["Recurrencias · cubos 50/30/20<br/>fondo de emergencia · DTI"]
        Plans["Plan de deudas<br/>suscripciones zombie"]
    end

    subgraph DATA["🗄️ Datos"]
        direction LR
        Repos["Repositorios por feature"]
        TxRepo["TransactionRepository<br/><b>única ruta que mueve saldos</b><br/>(transacciones atómicas)"]
        Services["Servicios<br/>motor de recurrencias · respaldo ·<br/>alertas · recordatorios · tasas"]
    end

    DB[("📱 SQLite local · Drift<br/>esquema v19 · 14 tablas")]

    subgraph PLATFORM["📲 Plataforma"]
        direction LR
        Notif["Notificaciones locales"]
        Auth["Huella / PIN"]
        Share["Share sheet<br/>(respaldo, CSV, diagnóstico)"]
        Play["Play in-app updates"]
    end

    Net{{"🌐 datos.gov.co<br/>(opcional, opt-in)"}}

    UI -->|observa| STATE
    UI -->|acciones| DATA
    STATE -->|watch| Repos
    STATE --> DOMAIN
    Repos --> DOMAIN
    Services --> TxRepo
    Repos --> DB
    TxRepo --> DB
    Services --> PLATFORM
    Services -.->|1 consulta/día| Net
```

### Capas por feature

Cada carpeta de `lib/features/<feature>/` sigue el mismo patrón:

```
features/<feature>/
├── data/          # Repositorios: watchX() (Stream) + escrituras en transacción
├── domain/        # Funciones puras: cálculos, reglas, semáforos (sin Flutter ni Drift)
└── presentation/  # Providers Riverpod + pantallas y widgets
```

**Features:** `accounts` · `transactions` · `categories` · `budgets` · `debts` · `recurring` ·
`goals` · `emergency` · `reports` · `dashboard` · `settings`

**Núcleo (`lib/core/`):** `database` · `money` (todo el dinero es `int` de pesos, nunca `double`) ·
`finance` · `notifications` · `security` · `diagnostics` · `tutorial` · `router` · `navigation` ·
`theme` · `widgets`

### Modelo de datos

```mermaid
erDiagram
    Accounts ||--o{ Transactions : "origen / destino"
    Credits ||--o{ Transactions : "gasto con tarjeta / pago"
    Categories ||--o{ Transactions : clasifica
    Categories ||--o{ Budgets : limita
    Credits ||--o{ InstallmentPurchases : "compras a cuotas"
    InstallmentPurchases ||--o{ Transactions : "cada cuota"
    Credits ||--o{ CreditPayments : "pagos (capital/interés)"
    Accounts ||--o{ RecurringRules : "sale de (cuenta)"
    Credits ||--o{ RecurringRules : "sale de (tarjeta)"
    RecurringRules ||--o{ Transactions : materializa
    Accounts ||--o{ Goals : "avance = saldo"
    InformalDebts ||--o{ InformalDebtEntries : movimientos

    Accounts { int saldo "pesos" real interestRateEa "CDT/ahorro" }
    Credits { int deuda int cupo real tasa }
    Transactions { string tipo "gasto/ingreso/transferencia" int monto }
    NetWorthSnapshots { date month "UNIQUE" int netWorth }
    UserSettings { string clave string valor }
    FinancialParameters { real usura int uvt }
```

---

## 🔄 Funcionamiento

### Registrar un movimiento

Todo cambio de saldo pasa por **un solo lugar** (`TransactionRepository`) dentro de una
transacción de base de datos. La UI no se refresca a mano: escucha streams de Drift.

```mermaid
sequenceDiagram
    actor U as Usuario
    participant F as Formulario (sheet)
    participant TR as TransactionRepository
    participant DB as SQLite (Drift)
    participant P as Providers (Riverpod)
    participant BA as BudgetAlertService

    U->>F: "Gasto $50.000 · Mercado · Tarjeta Visa"
    F->>TR: addTransaction(...)
    activate TR
    TR->>DB: BEGIN
    TR->>DB: INSERT transacción
    TR->>DB: UPDATE saldo (cuenta ↓ / deuda de tarjeta ↑)
    TR->>DB: COMMIT
    deactivate TR
    DB-->>P: stream emite cambios
    P-->>U: Inicio, Cuentas, Deudas y Presupuesto se repintan solos
    F->>BA: ¿se pasó del presupuesto?
    BA-->>U: 🔔 notificación (si aplica)
```

### Al abrir la app (y al volver a ella)

```mermaid
flowchart LR
    A([App abre / vuelve<br/>a primer plano]) --> L{¿Bloqueo<br/>activo?}
    L -->|sí| B[Huella / PIN]
    L -->|no| C
    B --> C["Refrescar hoy<br/>y este mes"]
    C --> D[Motor de recurrencias:<br/>materializa pagos fijos vencidos]
    D --> E[Reprogramar<br/>recordatorios]
    E --> F[Grabar snapshot de<br/>patrimonio del mes]
    F --> G{¿Opt-in de<br/>tasas activo?}
    G -->|sí, 1×/día| H[Consultar usura<br/>en datos.gov.co]
    G -->|no| I([Listo])
    H --> I
```

El motor de recurrencias está protegido contra doble ejecución (`_inFlight` + transacción),
así que abrir la app varias veces nunca duplica un pago fijo.

---

## 🧰 Stack

- **Flutter / Dart** `^3.11` — Android primero (iOS preparado, build vía Codemagic)
- **Drift** (SQLite) con migraciones en cascada `if (from < N)` y tests de migración
- **Riverpod 3** sin codegen · **go_router** (una sola ruta, el resto `Navigator.push`)
- **fl_chart** · **flutter_local_notifications** (zona `America/Bogota`) · **intl** (`es_CO`)
- **freezed** / **json_serializable** · **tutorial_coach_mark** · **share_plus** · **in_app_update**

Detalle y notas de versiones en [`STACK.md`](STACK.md).

---

## 🚀 Cómo correrla

```bash
# 1. Dependencias
flutter pub get

# 2. Codegen (solo si tocas tablas Drift o modelos Freezed; los .g.dart ya vienen commiteados)
dart run build_runner build --delete-conflicting-outputs

# 3. Calidad
flutter analyze
flutter test

# 4. Correr en un emulador/dispositivo
flutter run

# 5. E2E en emulador (integration_test)
flutter test integration_test/app_test.dart
```

**Build de release (AAB firmado):** requiere `android/key.properties` y el keystore de subida,
que **no** están en el repositorio. Ver [`docs/RELEASE.md`](docs/RELEASE.md).

---

## 📚 Documentación

| Documento | Contenido |
|---|---|
| [`ARCHITECTURE.md`](ARCHITECTURE.md) | Principios y patrones (léelo antes de añadir una feature) |
| [`STRUCTURE.md`](STRUCTURE.md) | Mapa de carpetas y archivos |
| [`CONVENTIONS.md`](CONVENTIONS.md) | Convenciones de código |
| [`STACK.md`](STACK.md) | Dependencias y herramientas |
| [`CONCERNS.md`](CONCERNS.md) | Riesgos, deuda técnica y fronteras conocidas |
| [`docs/RELEASE.md`](docs/RELEASE.md) | Firma, build y publicación en Play / App Store |
| [`docs/ROADMAP-V2-FLUJOS.md`](docs/ROADMAP-V2-FLUJOS.md) | Roadmap de flujos de dinero |
| [`docs/N36-N37-UNIFICACION.md`](docs/N36-N37-UNIFICACION.md) | Diseño de la unificación tarjeta ↔ crédito |
| [`docs/INVESTIGACION-FUNDACIONAL.md`](docs/INVESTIGACION-FUNDACIONAL.md) | Investigación de producto |

---

## 🔒 Privacidad

- **No se recopilan datos.** Todo vive en el teléfono; no hay cuentas de usuario ni analítica.
- El respaldo automático de Android está **desactivado** para que la base no suba a la nube sin tu permiso.
- La única conexión a internet es **opcional** (actualizar la tasa de usura) y viene apagada.
- Política completa: <https://alejovargaso.github.io/guaca-web/privacidad.html>

---

## 🗺️ Próximo

**Fase 7** (después del lanzamiento): backend propio, sincronización entre dispositivos y
consejos redactados con IA — sin romper el principio local-first.

---

## ⚖️ Licencia

**© 2026 Alejandro Vargas. Todos los derechos reservados.** Este código es público solo para
consulta; no se permite copiarlo, modificarlo, distribuirlo ni usarlo sin autorización escrita.
Ver [`LICENSE`](LICENSE).
