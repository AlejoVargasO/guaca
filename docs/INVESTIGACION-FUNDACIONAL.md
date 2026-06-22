> Informe fundacional generado por investigacion multi-agente verificada (24 agentes, 11 dominios). Datos de referencia: junio 2026.

## Resumen ejecutivo

Construir desde cero una app de finanzas personales para Colombia (Flutter + Drift local-first; backend NestJS + Prisma + PostgreSQL propio; IA con la API de Claude vía backend) es una apuesta sólida y bien temporizada. El hueco de mercado es claro y está triplemente respaldado: (1) las apps premium internacionales (YNAB ~US$109/año, Monarch ~US$99.99/año, hasta US$199 el tier Plus) NO conectan bancos colombianos porque dependen de Plaid, lo que las vuelve caras e inútiles aquí; (2) las "cajitas/bolsillos" de Nequi (~26M registrados / ~20M activos a mediados de 2025) y Daviplata (>19M) resuelven ahorro segmentado pero NO presupuesto ni vista consolidada entre billeteras/bancos/efectivo; y (3) el cierre de Mint (23-mar-2024) dejó huérfanos y desconfianza hacia "lo gratis que desaparece". El diferenciador defendible y muy colombiano es la gestión de deudas, incluidas las informales (gota a gota, fiado, préstamos familiares, vacas), que casi ninguna app modela, apoyada en un motor de amortización con bola de nieve/avalancha y la visibilización de la "trampa del pago mínimo".

La ventaja que ya tienes: un proyecto previo llegó al 75% (6/8 fases) con esquema Drift, arquitectura Riverpod 3.x, 12+8 categorías colombianas, transacciones atómicas, presupuesto con reset mensual y reportes fl_chart — todo reutilizable. Lo que quedó pendiente (créditos/deudas e importación/seguridad) es precisamente el corazón del diferenciador. La reconstrucción debe arrancar reutilizando esos patrones validados y poniendo el módulo de deudas en el centro.

Decisiones de arquitectura clave ya respaldadas por la investigación con versiones verificadas a junio 2026: dinero SIEMPRE en enteros (centavos), nunca double; sqlite3 3.x (sqlite3_flutter_libs está EOL); conversión de tasas E.A.→mensual con interés compuesto (i_m=(1+EA)^(1/12)-1), no dividiendo por 12; usura y UVT como parámetros actualizables (nunca hardcodeados). La IA debe llamarse solo desde el backend, enviando agregados (no PII cruda), con Sonnet 4.6 por defecto, Haiku 4.5 para clasificar y Opus 4.8 solo para análisis profundo, posicionando la app como educación/información financiera (NO asesoría regulada por la SFC). Cumplimiento: Ley 1581/2012 (autoridad SIC) con consentimiento previo, expreso e informado, más cláusulas de transmisión internacional para la IA en el exterior. Monetización: gratis al inicio, luego freemium en COP (~$12.000-16.000/mes, conversión conservadora 2-3%) + afiliados/lead-gen a fintechs verificadas como vía de mayor margen; nunca captar dinero ni recomendar instrumentos de inversión específicos. Captura para el MVP: entrada manual fluida + OCR/voz, sin scraping de SMS (prohibido por Play); Belvo/open finance como objetivo de mediano plazo (acceso regulado real ~2027-2028; Belvo desde ~US$1.000/mes).

# Informe Fundacional — App de Finanzas Personales para Colombia (Reconstrucción desde cero)

**Stack decidido:** Flutter + Drift (local-first) · Backend NestJS + Prisma + PostgreSQL en servidor propio · IA con la API de Claude vía backend · Gratis al inicio, monetizar después · Diferenciador = gestión de deudas (incl. informales)

**Fecha de referencia de datos:** junio 2026. Todas las cifras y versiones provienen de investigación verificada; cuando un dato fue marcado "refutado" o "incierto" se usa la corrección o se señala la incertidumbre.

---

## 1) Oportunidad y panorama competitivo (el hueco a atacar)

El mercado colombiano de PFM (gestión de finanzas personales) tiene tres bloques de competidores, y los tres dejan huecos atacables:

**a) Apps premium internacionales — fuertes pero inoperantes en Colombia.**
YNAB, Monarch y Copilot dependen de Plaid, que prácticamente solo cubre EE.UU./Canadá y parte de Europa. **Ninguna conecta bancos colombianos** ni maneja COP de forma nativa, y cobran en USD: **YNAB ~US$109/año, Monarch Core ~US$99.99/año** (en 2026 Monarch añadió un tier "Plus" a ~US$199/año, pero el rango base US$99-109 sigue vigente). En Colombia solo sirven con entrada 100% manual, lo que anula su ventaja (automatización). *No competimos con su producto; competimos con su incapacidad de operar aquí.*

**b) "Cajitas/bolsillos" de neobancos — ahorro segmentado, no presupuesto transversal.**
Nequi (~26M registrados / ~20M activos mensuales a mediados de 2025; la cifra de "24M" del research original quedó *imprecisa* — usar registrados vs. activos), Daviplata (>19M), Bancolombia "Bolsillos" (hasta 10 gratis), Nu "Cajitas" (~9,25% E.A.). Todas son funciones de ahorro **dentro de una sola cuenta**: no categorizan automáticamente, no dan presupuesto mensual real, ni consolidan el dinero repartido entre Nequi + Daviplata + banco + efectivo. **El valor central de nuestra app es esa capa de agregación + presupuesto transversal en COP** que los bancos no dan. Posicionamiento: "el cerebro encima de tus billeteras".

**c) Apps "básicas" del Play Store — molestas o poco fiables.**
Monefy/Money Manager funcionan en COP por entrada manual pero saturan de anuncios (y Monefy arranca por defecto en pesos mexicanos). Mobills/Organizze son más completas pero las quejas dominantes son **fallos de sincronización bancaria** que nunca se completan, incluso en Premium (con pedidos de reembolso). Wallet by BudgetBakers tiene errores de sync que corrompen historial. **Doble lección:** (1) la entrada manual rápida es "good enough" y deseada — no apostar todo a la automatización; (2) la sincronización es donde TODOS fallan; ganar ahí es ganar.

**d) Trauma post-Mint.** Intuit cerró Mint el **23-mar-2024** (~3.6M usuarios) y empujó a Credit Karma, que no replica presupuesto ni tendencias mensuales. Esto sembró desconfianza hacia "lo gratis que desaparece". Posicionamiento de **confianza y permanencia**: propiedad y exportación fácil del dato, modelo de negocio sostenible y explícito.

**e) Palanca regulatoria: Open Finance pasó a OBLIGATORIO.** El **Decreto 0368 (7-abr-2026)** vuelve obligatorias las Finanzas Abiertas para entidades vigiladas por la SFC. *Corrección importante de la verificación:* el cronograma NO es "Fase 1 en 2025 / Fase 2 en 2026" — la SFC tiene hasta ~oct-2026 para publicar estándares, el directorio opera ~abr-2027, y el acceso real por categorías llega ~2027-2028. **No anclar planeación a fechas optimistas.** Mientras tanto, el agregador Belvo ya cubre los principales bancos y billeteras (Nequi, Daviplata, Bancolombia, etc.) e hizo el primer acuerdo bilateral regulado con Nequi bajo la Circular 004/2024 (su "~90% de cuentas" es cifra autodeclarada de marketing, no auditada por terceros).

**Hueco a atacar (síntesis):** PFM en español colombiano nativo, en COP, con **(i)** agregación + presupuesto transversal, **(ii)** gestión de deudas informales como diferenciador, y **(iii)** una promesa de confianza/permanencia.

---

## 2) Esenciales del dominio financiero colombiano

Estos elementos distinguen una app "colombiana de verdad" de una genérica traducida:

- **Tasa de usura — parámetro, nunca hardcode.** La SFC certifica mensualmente el IBC y la usura = IBC × 1,5. Junio 2026: IBC consumo/ordinario = **19,19% E.A.**, usura = **28,79% E.A.**; consumo de bajo monto = **41,40% E.A.** Cambia cada mes (ene 24,36% → jun 28,79% en 2026). Almacenar como valor actualizable con fecha de vigencia; alertar cuando una deuda registrada se acerque/supere el techo.
- **Conversión de tasas con interés compuesto.** Las tasas se publican en E.A. La conversión correcta a mensual es **i_m = (1+EA)^(1/12) − 1** (ej. 15% E.A. → 1,1715% mensual, NO 1,25% por dividir entre 12; y 1,5% mensual = **19,56% E.A.**, no 18%). Esta es función núcleo del motor financiero.
- **Inflación de referencia:** 5,84% anual (mayo 2026). Útil para contexto educativo, no para cálculos críticos.
- **UVT 2026 = $52.374** (Resolución DIAN 000238 de 2025). Todos los umbrales tributarios se expresan en UVT, no en pesos fijos (declarar renta: ingresos ≥ 1.400 UVT = $73.323.600; sanción mínima 10 UVT = $523.740).
- **4x1000 (GMF):** 0,4% en retiros/transferencias; exención de una cuenta marcada hasta 350 UVT/mes = $18.330.900. Estimable como costo y con aviso al acercarse al tope.
- **Catálogo de instituciones** con tipo (banco tradicional / neobanco / billetera): Bancolombia, Davivienda, BBVA, Banco de Bogotá, Nu, Lulo, Nequi, Daviplata, MOVii.
- **Productos clave a modelar:** tarjeta de crédito (cupo total/disponible, fecha de corte, fecha límite de pago, periodo de gracia, pago mínimo, saldo a 1 cuota vs. a cuotas); libranza (Ley 1527/2012, descuento de nómina, tope 50% del ingreso — con salvedad del mínimo vital); CDT (plazo fijo, rentabilidad cierta, vencimiento con recordatorio) vs. FIC (liquidez, rentabilidad estimada/variable, no prometer cifras).
- **Centrales de riesgo (si se incluye salud crediticia, como educativa):** Datacrédito 150-950, TransUnion 100-713; el dato negativo permanece el doble del tiempo en mora con tope 4 años (Ley 1266/2008 + Ley 2157/2021 "Borrón y Cuenta Nueva"). El umbral de "buen score" en Datacrédito es orientativo (>670 o >700 según fuente).
- **Sector informal endémico:** solo ~35% accede a crédito formal; debe poder registrarse gota a gota, fiado y préstamos familiares como pasivos manuales.
- **Formato COP:** sin decimales, punto como separador de miles (es_CO) → $1.200.000.

---

## 3) Diferenciador de deudas (enfoque concreto y métricas)

Este es el foso defendible. Núcleo: un **motor de amortización mes a mes** (interés compuesto) más visibilización emocional/educativa.

**Motor y estrategias:**
- Implementar **bola de nieve, avalancha, híbrido y orden personalizado** simultáneamente, con **rollover automático** del pago liberado y **"snowflakes"** (abonos extra puntuales). Referente: Undebt.it (8 métodos, comparación lado a lado, export).
- **Comparador lado a lado**: fecha de liberación, intereses totales y ahorro vs. pagar solo mínimos.
- **Simulador what-if** estilo YNAB Loan Planner: pago→fecha, fecha→pago, abono único→impacto, con gráfico burndown.
- Matemáticamente avalancha y bola de nieve suelen diferir poco (ej. Experian: 25 vs 26 meses, $2.251 vs $2.213 de interés; diferencia ~$38). La decisión es **psicológica**: hay evidencia académica verificada (Gal & McShane, JMR 2012, ~6.000 consumidores) de que cerrar deudas pequeñas primero eleva ~14% la probabilidad de saldar TODA la deuda; reforzado por Brown & Lahey (JMR 2015), que advierte que el beneficio motivacional puede no compensar el interés extra. **Conclusión:** ofrecer ambos, nudge a bola de nieve para usuarios de baja constancia, sin esconder la avalancha.

**Trampa del pago mínimo (pantalla estelar):** mínimos de 1-2% son casi todo interés; con tasas altas, financiar al mínimo extiende la deuda años. Widget "Costo de pagar solo el mínimo" por tarjeta: meses, interés total y comparativa contra "pagar +X".

**Deudas informales (lo verdaderamente colombiano):**
- **Gota a gota:** tasas 20-40% mensual. *Corrección de la verificación:* la "E.A. ~380%" es una estimación alta según metodología — Datacrédito reporta 55-60% anual. **Presentar el costo real como un rango**, dependiente de frecuencia y plazo, con alerta educativa cuando supere la usura.
- **Fiado / préstamo familiar / vacas:** deuda sin interés, saldo corrido, abonos parciales, recordatorios suaves persona-a-persona ("quién me debe / a quién le debo").
- Aceptar interés en frecuencia diaria/semanal/quincenal y convertir a E.A. para concientizar.

**KPIs del dashboard de deudas:**
1. **DTI** con semáforo (verde <30% neto, ámbar 30-40%, rojo >40%).
2. **"Libre de deudas el [fecha]"** que se mueve con cada abono.
3. **Intereses pagados / por pagar** (acumulado y proyectado).

Recalcular en tiempo real ante cada cambio. UX de "pequeñas victorias": celebrar cada deuda cerrada, barra de progreso por deuda. *Validar la demanda de deudas informales con entrevistas* — la oportunidad se infiere de un vacío de mercado, no de demanda medida directamente.

---

## 4) Principios de UX/Producto

La retención se gana en dos momentos: el onboarding y la fricción del registro diario. Benchmarks: las apps financieras retienen ~22-30% en día 1 y caen a un rango amplio (~4-12%) en día 30. *Nota de verificación:* citar día 30 como rango, no como punto fijo "4,5%".

- **Captura como acción #1.** Debe sentirse instantánea (<3s, expectativa fijada por Cash App/Venmo). Botón flotante/atajo persistente, formulario con defaults inteligentes (último monto/categoría/comercio), confirmación de 1 toque, feedback visual <1s. KPI de producto de primer nivel: "tiempo-a-registrar-gasto".
- **Captura multicanal sin teclado (Colombia).** OCR de recibos y screenshots de Nequi/Daviplata, voz en español coloquial, y evaluar un canal WhatsApp (modelo Bili, cuya afirmación "45s→3s" es marketing no verificado). **Soportar siempre gastos en efectivo** (no rastreables).
- **Onboarding de valor en <60s sin vincular banco ni KYC.** ~70% abandona KYC >3 min. Permitir registrar el primer gasto y ver un insight antes de pedir datos pesados. Barra de progreso, una decisión por pantalla, copy que explique el porqué.
- **Categorización por IA por defecto** (85-95%+ de precisión) con corrección de 1 toque que entrene reglas implícitas por comercio/usuario; pedir revisión solo cuando la confianza es baja.
- **Dashboard calmado, divulgación progresiva.** UN número primario (ej. "disponible este mes" o flujo neto), resto bajo demanda. Gráficos sobre tablas. Cuatro superficies: patrimonio/saldo, flujo de caja (barras ingresos-vs-gastos + línea de balance, ventana 30/60/90), feed de transacciones, presupuestos/metas. Personalizar por uso, no exigir configuración.
- **Gamificación de hábitos sanos:** streak de "registrar gastos", progreso hacia metas, micro-celebraciones, copy empoderador (no punitivo). EVITAR mecánicas que premien gastar. *Nota:* las cifras "+48% engagement / +47% retención" son promocionales y no verificables; no usarlas como metas internas. La misatribución de ">65% retención de Cleo" fue refutada (es un benchmark sectorial, no de Cleo).
- **Accesibilidad como diferenciador** (no obligatoria en Colombia pero amplía mercado): WCAG 2.2 como baseline, no depender solo de rojo/verde (icono+texto+color), targets de toque grandes, foco visible, escalado de fuente, resumen textual por cada gráfico.
- **Errores a evitar:** onboarding sobrecargado, dashboard saturado, registro tedioso, exceso de notificaciones (ajustables, no judgmentales), dark patterns y costos ocultos.

---

## 5) Arquitectura técnica recomendada

### 5.1 Stack Flutter — paquetes con versión verificada (junio 2026)

> Fijar en `pubspec.yaml` y **commitear `pubspec.lock`**.

| Paquete | Versión | Notas |
|---|---|---|
| flutter_riverpod | ^3.3.2 | Estado + DI con code-gen `@riverpod`; AsyncValue sellado; `value` (ex `valueOrNull`); reintento automático |
| riverpod_annotation | ^4.0.3 | |
| riverpod_generator | ^4.0.4 (dev) | **Conflicto analyzer real** — ver 5.6 |
| drift | ^2.34.0 | Persistencia tipada y reactiva |
| drift_dev | ^2.34.1 (dev) | |
| **sqlite3** | **^3.3.3** | Empaqueta SQLite vía build hooks. **NO usar `sqlite3_flutter_libs` (EOL, `0.6.0+eol`)** |
| path_provider | ^2.1.6 | |
| go_router | ^17.3.0 | Navegación declarativa + guards de auth/biometría |
| freezed | ^3.2.5 (dev) | Sintaxis 3.x usa clases `abstract`/`sealed` (difiere de 2.x) |
| freezed_annotation | ^3.1.0 | |
| json_serializable | ^6.14.0 (dev) | |
| build_runner | ^2.15.0 (dev) | analyzer >=8.0.0 <14.0.0 |
| fl_chart | ^1.2.0 | Pie + bar charts (ya validado en proyecto previo) |
| intl | ^0.20.2 | `NumberFormat.currency(locale:'es_CO', decimalDigits:0)` |
| flutter_local_notifications | ^21.0.0 | Con timezone (alertas presupuesto/pagos) |
| **money2** ^6.3.0 / **decimal** ^3.2.4 | (elegir una o usar enteros) | Estrategia de dinero — ver 5.3 |

*Nota de la lección previa:* el proyecto anterior corrió **sin build_runner** (DAOs plain Dart, `.g.dart` editado a mano) por restricción de worktree CI. **Decidir entorno de build** (ver Decisiones Clave): si se desarrolla en máquina local con Flutter CLI, usar build_runner simplifica todo.

### 5.2 Arquitectura de capas (oficial Flutter 2026)
Feature-first + MVVM + repositorio. Estructura:
```
lib/core/        → router, theme, di, formatters (dinero/COP), db
lib/features/<x>/
   data/         → drift DAOs + repos impl
   domain/       → entities + repos abstractos + use-cases
   presentation/ → providers (@riverpod) + screens + widgets
lib/shared/
```
Repositorios abstractos para testear con fakes. Use-cases para lógica financiera compleja (saldos, conciliación, amortización). Flujo unidireccional. Drift como **fuente de verdad**; Riverpod solo para estado/cache de UI (su persistencia offline es experimental — no usarla para datos financieros críticos).

### 5.3 Modelo de datos a alto nivel (dinero en enteros/centavos)

**Regla de oro: NUNCA `double` para dinero.** Almacenar en **enteros (centavos)** como fuente de verdad; columna Drift `integer()`/`int64()` (BigInt en web), nunca `real`. Convertir solo para presentación. Alternativas tipadas: money2 (tipo `Fixed`) o decimal — elegir UNA y centralizar conversiones/redondeo en una utilidad de dominio. **Decisión a tomar:** minor unit interno en centavos (1 peso = 100) vs. pesos enteros (decimalDigits 0). Definir antes de la primera migración.

Esquema base (reutilizable del proyecto previo, ya validado):
- **Accounts** (name, type enum {bancolombia, avVillas, nequi, efectivo, otro}, initialBalance, currentBalance)
- **Transactions** (amount [centavos], type {expense/income}, categoryId, accountId, date, description, createdAt)
- **Categories** (name, icon, color hex, isDefault, isHidden, type {expense/income/both}) — 12 gasto + 8 ingreso colombianas, seed idempotente
- **Budgets** (categoryId, monthlyLimit, month, year) — reset mensual automático, umbrales 60%/85%
- **Credits** (type {creditCard/loan}, name, bank, amounts, paymentDay, cutDay, installments, tasaEA) — *pendiente en proyecto previo*
- **InformalDebts** (type {theyOweMe/iOweThem}, personName, amount, isPaid, frecuencia, tasaPeriodica, createdAt) — *pendiente en proyecto previo*

Parámetros configurables (tabla aparte, nunca en código): `tasaUsura`/`IBC` por modalidad con fecha de vigencia, `UVT` anual.

**Patrón crítico — transacciones atómicas:** insert/update/delete de transacción + actualización de `currentBalance` SIEMPRE dentro de `db.transaction()`; `delta = (type==expense) ? -amount : +amount`. Si falla uno, Drift revierte ambos. Copiar exactamente para el módulo de créditos.

### 5.4 Patrón de sincronización (cliente SQLite ↔ servidor PostgreSQL)
**Delta-sync server-authoritative** (no CRDT por defecto — la app es mayormente single-user por cuenta):
- Cada tabla sincronizable: `id` UUID generado en cliente (evaluar v4 vs v7 ordenable), `updatedAt` (timestamptz indexado), `version` (concurrencia optimista), `deletedAt` (tombstone).
- **PULL incremental** por sync-token: `GET /sync/pull?since=<token>&limit=N` devuelve cambios + tombstones + nuevo token.
- **PUSH** de operaciones encoladas: `POST /sync/push` con lote {clientId, opId UUID, ids, version base}. Idempotencia por (clientId, opId).
- **Orden push-antes-de-pull**; conflictos **LWW a nivel de campo** enviando solo campos cambiados.
- Reservar CRDT (Automerge) solo si hubiera co-edición concurrente real del mismo registro. Alternativas gestionadas (PowerSync server-authoritative LWW, ElectricSQL con CRDT) si el time-to-market prima sobre el control — pero para cumplimiento financiero CO conviene mantener el dato en nuestro Postgres autoadministrado.

### 5.5 Backend y autenticación
- **Init:** `npm create prisma@latest -- --template nestjs`. **Prisma 7** (v7.6.0, 27-mar-2026) usa generator `prisma-client` (emite TypeScript a `src/generated/prisma`, import con `/client`) y **requiere driver adapter** `@prisma/adapter-pg`. `PrismaService extends PrismaClient` con `PrismaPg` en el constructor. Migraciones con `prisma migrate deploy` como **job/entrypoint separado**, no en el arranque de la API.
- **Estructura NestJS:** AuthModule, UsersModule, SyncModule, PrismaModule global. `ValidationPipe` global (whitelist), `JwtAuthGuard` como APP_GUARD con `@Public()` para /auth/login y /auth/refresh, `ThrottlerModule` en login/refresh. Versiones: NestJS 11, @nestjs/passport 11.0.5.
- **Auth segura:** **argon2id** para passwords (no bcrypt). Access token **~15 min** + refresh **7-30 días**, firmados con secretos separados. Persistir el refresh **HASHEADO (argon2)** con familia/sessionId. **Rotación** en cada /refresh + **detección de reuso** que revoca toda la familia. Modelo `RefreshToken { id, userId, tokenHash, family, expiresAt, revokedAt }`. Cron de limpieza de expirados. Logout remoto de todos los dispositivos.

### 5.6 Seguridad
- **Riesgo de code-gen verificado:** conflicto de `analyzer` entre riverpod_generator (analyzer ^12) y drift_dev (analyzer ^13), mutuamente incompatibles. Mitigación: integrar generadores uno por uno, fijar versiones exactas, `dependency_overrides` de analyzer como plan B, bloquear `pubspec.lock`, correr `dart pub deps`. (El issue #4698 citado originalmente estaba cerrado y trataba de otro conflicto.)
- **Cliente Android:** **NO** usar `EncryptedSharedPreferences`/`EncryptedFile` (oficialmente DEPRECADOS). Ruta moderna: **DataStore + Google Tink** (AES-256-GCM) con MasterKey en **Android Keystore** (StrongBox cuando exista). Para datos estructurados: cifrar la base local con **SQLCipher**. TLS 1.3 + certificate pinning, sin cleartext. **BiometricPrompt BIOMETRIC_STRONG + CryptoObject** ligado al Keystore para operaciones sensibles. R8/ofuscación.
- **Secretos:** NUNCA API keys ni tokens en el cliente/repo/bundle; enrutar IA y servicios por el backend-proxy. (Ley 1273/2009 agrava penas por afectación a sistemas del sector financiero.)
- **Infra:** Nginx como TLS terminator enrutando por subdominio (api.<dominio> → NestJS); docker-compose propio, red interna y **Postgres propio** (volumen, rol y credenciales separados); puertos no publicados al host; secretos vía Docker secrets. Backups con cron (rol read-only `nest_backup`, dumps cifrados off-site, pruebas de restauración; definir RPO/RTO).

---

## 6) IA para consejos

- **Patrón obligatorio:** el frontend habla SOLO con tu backend; el backend es el único que llama a `api.anthropic.com` con `ANTHROPIC_API_KEY` como secreto de servidor. Endpoints propios `POST /api/chat`, `POST /api/advice`. (CORS no soportado en ZDR, lo que de todos modos obliga a proxy backend.)
- **Modelos y ruteo (precios oficiales jun 2026, input/output por MTok):**
  - **Haiku 4.5** ($1/$5, 200K ctx) → clasificar gastos, detectar intención, respuestas simples.
  - **Sonnet 4.6** ($3/$15, 1M ctx) → **caballo de batalla** del chat y consejos estándar.
  - **Opus 4.8** ($5/$25, 1M ctx) → SOLO análisis financiero profundo bajo demanda. (Opus 4.8 usa thinking adaptativo; instrucciones agresivas tipo "CRÍTICO: DEBES" sobre-disparan — calibrar el prompt.)
  - Un clasificador barato (Haiku) decide si escalar a Opus.
- **Patrón de contexto = AGREGADOS, no PII cruda.** Función `buildFinancialSummary(userId)` que produzca totales por categoría, tendencias, ratios, próximos vencimientos en **JSON con claves ordenadas** (para el caché). Seudonimizar (quitar cédula/nombre/número de cuenta → IDs internos). Para tablas grandes que requieran cómputo, `code_execution` server-side en vez de volcar filas. Esto baja costo Y exposición simultáneamente.
- **Prompt engineering Colombia + cumplimiento:** dos system prompts versionados (chat / análisis) con contexto local (COP, IVA 19%, UVT, CDT/FIC/cesantías/libranza) y **reglas que prohíban recomendar instrumentos de inversión específicos** y obliguen disclaimer "información/educación financiera, no asesoría de inversión". La asesoría en mercado de valores está reservada a entidades vigiladas por la SFC (Decreto 661/2018). Mantener el system prompt **congelado byte a byte** para aprovechar caché (no interpolar fecha/nombre dentro).
- **Privacidad:** Anthropic NO entrena con datos de API comerciales; retención mínima por defecto; usar modelos **ZDR-eligible** (Opus 4.8/Sonnet 4.6/Haiku 4.5 — **NO Fable 5/Mythos 5**, que exigen 30 días). *Corrección:* la cifra "7 días" no aplica al path ZDR de la API comercial; no citarla. Por abuso/requerimiento legal pueden retenerse hasta 2 años. Solicitar arreglo ZDR si el volumen lo justifica; evitar Batch/Files API para datos sensibles si se quiere ZDR estricto.
- **Control de costos:** **prompt caching** del system prompt (lectura ~0.1x; escritura 1.25x/5min, 2x/1h; verificar `usage.cache_read_input_tokens>0`); **Batch API −50%** para categorización masiva y resúmenes mensuales nocturnos; **límites por usuario** (rate limiting, max_tokens acotado, count_tokens antes de enviar, cuota de análisis profundo/mes con Opus); streaming para respuestas largas.
- **Tool use (opcional MVP):** si se adopta, separar tools de **solo-lectura** (auto, consultar saldo) de tools de **escritura** (presupuestos/metas/movimientos) que DEBEN pasar por confirmación humana en la UI y validación en backend. Nunca dejar que el modelo mueva dinero sin aprobación explícita.

---

## 7) Captura de datos (qué sí ya y qué dejar para después)

**Ahora (MVP), costo ~cero:**
- **Entrada manual fluida** (rápida, con defaults) como pilar — deseada por muchos usuarios y la única vía para efectivo e informal.
- **OCR de recibos/screenshots** y **voz** en español coloquial.
- **Importación manual de extractos** PDF/CSV/Excel como respaldo y carga histórica (detectar PDF con texto vs. escaneado→OCR; mantener plantillas por banco; presupuestar mantenimiento, cada banco cambia formato).

**Con cautela (zona gris de política):**
- **NotificationListenerService** funciona técnicamente (plugin `notification_listener_service` v1.0.0) pero **finanzas personales NO figura** entre los casos de uso permitidos por Google Play (solo: foco, launchers/widgets, wearables salud). Riesgo real de rechazo. Si se usa: consentimiento in-app explícito, procesamiento local, describir el uso financiero como función central, completar Financial features declaration, declarar `FOREGROUND_SERVICE_SPECIAL_USE` (revisión manual), y **distribuir SIEMPRE por Google Play** (sideload bloquea el listener por "Restricted Settings" en Android 13/14). Tener plan B.

**Prohibido:**
- **NO usar READ_SMS/RECEIVE_SMS/READ_CALL_LOG** — la política de finanzas personales/préstamos de Play lo prohíbe (endurecido abr-2025). Nada de scraping de SMS.

**Después (mediano plazo):**
- **Belvo** (agregador, cubre Nequi/Daviplata/bancos): prototipar gratis en Sandbox; producción desde **~US$1.000/mes** (plan Launch) — activar solo con tracción/ingresos.
- **Open Finance regulado** (Decreto 0368/2026): acceso real ~2027-2028; monitorear cronograma SFC. Diseñar la capa de captura con interfaz abstracta `FuenteDeMovimientos` (manual, extractos, agregador, open finance) para enchufar sin reescribir.

---

## 8) Monetización (opciones y cuándo activarlas)

**Principio:** gratis al inicio para ganar confianza (post-Mint) y tracción; activar ingresos cuando haya base activa.

**Fase de lanzamiento (gratis):** sin anuncios intrusivos (diferenciador percibido inmediato frente a Monefy). Comunicar propiedad/exportación del dato y modelo sostenible.

**Fase de monetización temprana:**
- **Afiliados/lead-gen — pilar de mayor margen.** Payouts por aprobación US$50-250+ (hasta US$750/usuario calificado en inversión, p. ej. Exness; condicionado a geo/primer depósito). Construir un **comparador/marketplace con tracking** desde temprano. Empezar por **acuerdos directos con fintechs colombianas** (Tyba, Tributi, Lulo, Addi, RappiPay, Nu) que pagan más y generan confianza; complementar con red (financeAds/Admitad).
- **Freemium** en COP: precio ancla **~$12.000-16.000/mes** (US$2.99-4), anual descontado. **Conversión conservadora 2-3%**. Reservar a premium: sincronización bancaria (open finance), reportes avanzados, categorías/presupuestos ilimitados, exportación, multi-dispositivo. Entregar quick-win en 7-14 días. Referencia LATAM: Kuanto ~US$5/mes (entra a Colombia 2026).

**Capa secundaria:** publicidad in-app NO como pilar — *corrección:* el CPM Colombia real es ~US$1.50-3 (no US$0.82, dato refutado), pero sigue siendo marginal para un publisher pequeño. Preferir promociones contextuales de productos afiliados (mejor eCPM).

**Fase 2-3:** datos agregados B2B vía open finance, marca blanca, corretaje de seguros (con intermediario autorizado por la SFC). Condicionado a consentimiento por capas, anonimización y posible alianza con vigilado; respetar Ley 2300/2023 en frecuencia/opt-in.

**Líneas rojas:** NUNCA captar recursos del público (delito penal, 120-240 meses, alcanza a quien "colabora"); NUNCA listar productos de emisores no verificados como vigilados por la SFC; NUNCA dar recomendaciones de inversión individualizadas (reservadas a vigilados SFC/RNPMV).

---

## 9) Cumplimiento y seguridad (Ley 1581, Play Store)

**Estatus regulatorio:** mientras la app **solo registre/gestione las finanzas del propio usuario sin custodiar dinero ajeno**, queda **fuera de la SFC** y de SARLAFT. Documentarlo explícitamente en arquitectura y términos. Reevaluar de inmediato si se añaden pagos, saldos custodiados, crédito o billetera.

**Protección de datos (autoridad: SIC):**
- **Ley 1581/2012** (habeas data general) + Decreto 1377/2013 (compilado en Decreto 1074/2015). **Autorización previa, expresa e informada** (opt-in, sin casillas premarcadas), granular y revocable, con prueba (fecha, versión de política, mecanismo).
- **Política de Tratamiento** pública + Aviso de Privacidad; canal PQRS; derechos del titular (acceso, rectificación, supresión, revocación, exportación) con plazos (consultas 10 días hábiles, reclamos 15).
- **RNBD:** probablemente **NO obligatorio** si el responsable es persona natural o sociedad/ESAL con activos < 100.000 UVT; aun así cumplir todas las demás obligaciones. Verificar la entidad responsable.
- **Transmisión internacional (IA en el exterior):** tratar a Anthropic como **Encargado**, firmar **Contrato de Transmisión**. *Correcciones de la verificación:* (a) la **Circular Externa 002/2025** trata de transferencia de **tecnología**, NO es la norma marco general; la lista de países adecuados vive en la **Circular Única** (Cap. 3, Título V) y las cláusulas modelo en la **Circular Externa 003/2025** (opcional). (b) **EE.UU. SÍ figura hoy como país con nivel adecuado** en la lista vigente de la SIC, así que enviar datos a un proveedor con datos en EE.UU. no exige por sí mismo cláusulas/consentimiento adicional por destino inadecuado — verificar la versión vigente al implementar. En todo caso: minimizar/seudonimizar e informarlo en la política.

**Google Play (2025-2026):**
- Completar **Financial features declaration**.
- **Data safety** declarando "Financial info" y device IDs; mantener coherencia exacta con la Política de Tratamiento y lo que recolectan los SDKs.
- **Prominent disclosure in-app** sincronizada con el consentimiento.
- Política de privacidad enlazada; minimización de permisos; **sin SMS/Call Log**.

**Seguridad técnica:** ver §5.6 (DataStore+Tink, SQLCipher, TLS+pinning, BiometricPrompt STRONG, backend-proxy de secretos).

---

## 10) Riesgos y mitigaciones

| Riesgo | Severidad | Mitigación |
|---|---|---|
| Conflicto analyzer en code-gen (riverpod_generator ^12 vs drift_dev ^13) | Alta | Versiones exactas, `dependency_overrides`, generadores uno a uno, `pubspec.lock` commiteado, validar en CI |
| `sqlite3` build hooks no estables en el canal Flutter exacto | Media | Validar build release por plataforma antes de quitar `sqlite3_flutter_libs` |
| Rechazo/retiro de Play por notification listener (zona gris) | Alta | Distribuir solo por Play, consentimiento explícito, plan B manual/open finance |
| Demanda de deudas informales inferida, no medida | Media | Validar con entrevistas antes de invertir todo el alcance en el MVP |
| Sincronización poco fiable (donde todos fallan) | Alta | LWW server-authoritative + UX de reconciliación clara; entrada manual siempre disponible |
| Costo Belvo ~US$1.000/mes sin ingresos | Media | Sandbox gratis; activar producción solo con tracción |
| Cruzar a "asesoría" de inversión o captación | Crítica (penal) | Disclaimers, solo educación/comparador, listar solo vigilados SFC, validar con abogado financiero CO |
| Dinero con `double` → errores de redondeo | Alta | Enteros/centavos, utilidad de dominio centralizada, tests golden |
| Tasas hardcodeadas (usura/UVT cambian) | Media | Parámetros con fecha de vigencia, feed o entrada manual |
| Neobanco (Nequi/Daviplata) lanza presupuesto transversal | Media | Posicionarse como "cerebro encima de tus billeteras"; profundizar deudas informales (difícil de copiar) |
| Dependencia de cifras autodeclaradas/promocionales | Baja | No usarlas como metas internas (Belvo 90%, gamificación +48%, Bili 45s→3s) |

---

## 11) Roadmap por fases propuesto para la reconstrucción

La reconstrucción **reutiliza** los patrones validados del proyecto previo (esquema Drift, Riverpod 3.x, categorías colombianas, CurrencyFormatter, transacciones atómicas, presupuesto, reportes fl_chart) y pone el **diferenciador de deudas** en el centro, completando lo que quedó pendiente.

1. **Fase 0 — Fundación técnica y decisiones bloqueantes.** Resolver entorno de build (build_runner sí/no), estrategia de dinero (centavos), conflicto analyzer, locale es_CO. Esqueleto feature-first + go_router + DI + CurrencyFormatter + tabla de parámetros (usura/UVT).
2. **Fase 1 — Cuentas + catálogo de instituciones colombianas** (billeteras/neobancos/bancos) y categorías 12+8 con seed idempotente.
3. **Fase 2 — Transacciones atómicas + categorización** (manual fluida con defaults, swipe-to-delete con undo).
4. **Fase 3 — Dashboard calmado** (un número primario, divulgación progresiva, KPIs reactivos).
5. **Fase 4 — Presupuestos** (reset mensual, semáforo 60/85, notificaciones).
6. **Fase 5 — DIFERENCIADOR: motor de deudas** (tarjetas con trampa del pago mínimo; créditos sistema francés; deudas informales gota a gota/fiado/familiares; bola de nieve/avalancha/what-if; KPIs DTI / libre-de-deudas / intereses).
7. **Fase 6 — Reportes** (pie + bar 6 meses, fl_chart) y motor financiero CO (conversión E.A.↔mensual, alertas de usura).
8. **Fase 7 — Backend NestJS + Prisma 7 + Postgres + Auth** (argon2id, refresh rotado/hasheado) y **SyncModule** delta-sync (local-first sigue siendo la fuente de verdad).
9. **Fase 8 — IA de consejos vía backend** (agregados, ruteo Haiku/Sonnet/Opus, prompts CO con disclaimers, prompt caching).
10. **Fase 9 — Captura avanzada** (OCR/voz; importación de extractos; evaluar notification listener con plan B).
11. **Fase 10 — Cumplimiento y seguridad de cara a publicación** (consentimiento 1581, Política de Tratamiento, Data safety, prominent disclosure, SQLCipher, BiometricPrompt, pinning) y **publicación en Play (gratis)**.
12. **Fase 11 — Monetización** (comparador/afiliados con fintechs CO; freemium en COP) y, más adelante, Belvo/open finance + B2B.

---

## Anexo A - Decisiones clave a tomar

### Entorno de build y code-gen
**Contexto:** El proyecto previo corrió sin build_runner (DAOs plain Dart, .g.dart manual) por restricción de worktree CI. Además existe un conflicto verificado de analyzer entre riverpod_generator (^12) y drift_dev (^13).

**Opciones:**
- Desarrollar en máquina local con Flutter CLI y usar build_runner completo (simplifica drift/riverpod/freezed)
- Mantener el patrón plain Dart sin build_runner (más control en CI pero más trabajo manual)

**Recomendacion:** Si la reconstrucción se hace en máquina de desarrollo local (no worktree CI), usar build_runner: simplifica el código. En cualquier caso, fijar versiones exactas, tener dependency_overrides de analyzer como plan B, commitear pubspec.lock e integrar generadores uno por uno.

### Representación del dinero (minor unit)
**Contexto:** Regla firme: nunca double. Pero hay que decidir la unidad interna y si usar paquete o enteros puros. El COP en la práctica no usa centavos.

**Opciones:**
- Enteros-centavos puros (1 peso = 100), sin dependencias
- Pesos enteros (decimalDigits 0), más simple para COP mononeda
- money2 (tipo Fixed, multimoneda)
- decimal (aritmética exacta)

**Recomendacion:** Enteros-centavos puros centralizados en una utilidad de dominio Money, o pesos enteros si se confirma mononeda COP definitiva. Decidir ANTES de la primera migración Drift porque afecta el esquema. money2 solo si se prevé multimoneda.

### Alcance del módulo de deudas informales en el MVP
**Contexto:** Es el diferenciador, pero su demanda se infiere de un vacío de mercado, no de demanda medida directamente.

**Opciones:**
- Incluirlo completo como diferenciador de lanzamiento
- Validar primero con entrevistas y lanzar una versión mínima (registrar quién debe / a quién se debe) y expandir

**Recomendacion:** Incluir una versión mínima en el MVP (registro de gota a gota/fiado/préstamos familiares con saldo corrido y recordatorios) validando en paralelo con entrevistas; expandir motor (conversión a E.A., planes de salida) según respuesta.

### Estrategia de captura de movimientos para el MVP
**Contexto:** Notification listener está en zona gris de Play (finanzas no es caso permitido); Belvo cuesta ~US$1.000/mes; open finance regulado real llega ~2027-2028; SMS está prohibido.

**Opciones:**
- Solo entrada manual + OCR/voz + importación de extractos (riesgo cero de política, costo ~cero)
- Agregar notification listener con consentimiento y plan B (mayor cobertura, riesgo de rechazo)
- Integrar Belvo desde producción (robusto pero costoso)

**Recomendacion:** MVP con entrada manual fluida + OCR/voz + importación de extractos. Diseñar interfaz FuenteDeMovimientos para enchufar Belvo/open finance después. Evaluar notification listener solo si se distribuye por Play y con plan B, sin scraping de SMS.

### Motor de sincronización: propio vs gestionado
**Contexto:** Hay que sincronizar SQLite (cliente) con PostgreSQL (servidor). Local-first es la fuente de verdad.

**Opciones:**
- SyncModule propio en NestJS (delta-sync server-authoritative, LWW por campo)
- PowerSync / ElectricSQL gestionado (más rápido, dependencia externa)

**Recomendacion:** SyncModule propio con delta-sync server-authoritative y LWW a nivel de campo: para datos mayormente single-user cubre el 90% y mantiene el dato en Postgres autoadministrado (mejor para cumplimiento financiero CO). No adoptar CRDT salvo co-edición concurrente real.

### Modelo de monetización inicial
**Contexto:** Gratis al inicio; afiliados/lead-gen es el de mayor margen; freemium es viable pero de baja conversión (2-3%).

**Opciones:**
- Afiliados directos con fintechs colombianas (Tyba, Tributi, Lulo, Addi, RappiPay, Nu)
- Red de afiliados internacional (financeAds/Admitad)
- Freemium en COP (~$12.000-16.000/mes)
- Combinación: gratis con afiliados primero, freemium después

**Recomendacion:** Lanzar gratis sin anuncios intrusivos; activar primero afiliados directos con fintechs colombianas (más payout y confianza) vía un comparador con tracking; introducir freemium en COP cuando haya base activa. Nunca captar dinero ni recomendar instrumentos de inversión específicos.

### Encuadre legal de la app y validación con abogado
**Contexto:** Mientras no custodie dinero ajeno queda fuera de la SFC; la frontera educación/comparador vs asesoría regulada es delicada y penalmente sensible.

**Opciones:**
- Operar estrictamente como educación + comparador + lead-gen con disclaimers
- Aspirar a recomendaciones personalizadas de inversión (exige aliarse con vigilado SFC o registro RNPMV)

**Recomendacion:** Mantenerse como educación/información + comparador + lead-gen, con disclaimers visibles ('no somos entidad vigilada por la SFC', 'no constituye asesoría de inversión'), y validar el encuadre con un abogado financiero colombiano antes de lanzar. Reevaluar el estatus si se añaden pagos/custodia.

### Proveedor y región de datos para la IA (ZDR)
**Contexto:** La IA procesa datos financieros en el exterior; hay que cumplir Ley 1581 y elegir modelos compatibles con retención mínima.

**Opciones:**
- Modelos ZDR-eligible (Opus 4.8/Sonnet 4.6/Haiku 4.5) con arreglo ZDR
- Retención estándar mínima sin ZDR (permite Batch/Files)
- Modelos Covered (Fable 5) que exigen 30 días de retención

**Recomendacion:** Usar modelos ZDR-eligible (Sonnet 4.6 por defecto, Haiku para clasificar, Opus para análisis profundo); NO Fable 5. Solicitar arreglo ZDR si el volumen lo justifica; enviar solo agregados seudonimizados; declarar la transmisión internacional en la política (EE.UU. hoy figura como país con nivel adecuado ante la SIC — verificar versión vigente).

---

## Anexo B - Vacios y mejoras (critico de completitud)

**Faltantes detectados:**
- TÉCNICO — Estrategia de iOS / multiplataforma ausente: el informe es 100% Android (Play Store, Keystore, Tink, NotificationListenerService). Flutter es multiplataforma pero no se menciona iOS App Store (revisión, IAP de Apple 30%, Keychain, Face/Touch ID, ATT), ni si iOS es out-of-scope. Esto afecta TAM, monetización (comisiones de tiendas vs. afiliados) y arquitectura de seguridad cliente.
- NEGOCIO — Validación de demanda real y tamaño de mercado cuantificado: el diferenciador (deudas informales) se reconoce como 'inferido, no medido', pero NO hay plan de descubrimiento de clientes concreto (cuántas entrevistas, segmento, hipótesis falsables), ni estimación de TAM/SAM/SOM, ni proyección de unit economics (CAC, LTV, payback). El comparador de afiliados se presume 'mayor margen' sin datos de volumen de tráfico necesario para que rinda.
- TÉCNICO — Plan de QA, testing y observabilidad casi inexistente: solo se mencionan 'golden tests' para dinero. Falta estrategia de testing del motor de amortización (caso más crítico y propenso a error), pruebas de sincronización/conflictos, crash reporting (Sentry/Crashlytics), analítica de producto para medir el KPI 'tiempo-a-registrar-gasto', y CI/CD pipeline.
- COSTOS/NEGOCIO — Modelo de costos de infraestructura y de IA sin cuantificar: se cita el precio por MTok de los modelos pero NO hay estimación de costo de IA por usuario/mes ni umbral de sostenibilidad frente a un ARPU de ~$12-16k COP. Tampoco hay costo del VPS/servidor propio, ancho de banda, backups off-site. Riesgo: que el feature de IA haga inviable el freemium.
- PRODUCTO — Estrategia de go-to-market y adquisición de usuarios ausente: cómo se consiguen los primeros usuarios (ASO, contenido, comunidades, referidos, PR). 'Gratis para ganar tracción' no es un canal. Sin GTM, el plan de afiliados (que depende de volumen) no tiene base.
- LEGAL — DUDA sobre encuadre de centrales de riesgo y datos sensibles: el informe trata datos financieros pero no aborda si registrar deudas/score de terceros (gota a gota, 'quién me debe') implica tratar datos personales de NO usuarios (los deudores/acreedores nombrados), lo que dispara obligaciones de la Ley 1581 hacia terceros sin su consentimiento. Es un riesgo legal real no cubierto.
- TÉCNICO — Modelo offline-first vs. sincronización: ambigüedad sin resolver: se dice 'Drift es fuente de verdad' Y 'delta-sync server-authoritative con LWW'. Estos dos principios chocan en conflictos. Falta definir la política exacta de resolución, manejo multi-dispositivo del mismo usuario, y qué pasa con datos creados offline durante días.
- VERIFICACIÓN PENDIENTE — Afirmación de Prisma 7 y compatibilidad del stack backend: 'Prisma 7 v7.6.0 (27-mar-2026)' con generator nuevo y driver adapter obligatorio es una afirmación de versión muy específica que conviene verificar contra documentación oficial (Context7) antes de comprometer arquitectura, igual que se hizo con el stack Flutter.
- NEGOCIO — Análisis de viabilidad del equipo / recursos / cronograma: 12 fases sin estimación de esfuerzo, sin definir si es un solo desarrollador o equipo, sin timeline ni hitos de financiación. Un roadmap de 12 fases con backend + IA + cumplimiento + 2 plataformas es ambicioso para validar el '75% previo reutilizable'.
- PRODUCTO — Estrategia de respaldo, exportación y portabilidad del dato: el posicionamiento clave es 'confianza/permanencia post-Mint' y 'propiedad del dato', pero no hay especificación del mecanismo de export/import (formatos, backup en la nube del usuario, recuperación tras desinstalar). Es la promesa central de marca sin implementación definida.

**Sugerencias:**
- Añadir una sección explícita de alcance de plataforma: declarar iOS in/out-of-scope. Si in-scope, cubrir App Store review guidelines para apps financieras, IAP vs. pagos externos (afecta margen del freemium), Keychain/Secure Enclave en lugar de Keystore/Tink, biometría LocalAuthentication, App Tracking Transparency, y el costo de mantener dos rutas de seguridad nativa.
- Insertar una Fase 0.5 de 'Descubrimiento de cliente' ANTES de construir el módulo de deudas: 15-20 entrevistas con usuarios de gota a gota/fiado, con hipótesis falsables ('¿registrarían estas deudas en una app?', '¿confían?'). Definir criterio de go/no-go para el alcance del diferenciador.
- Modelar costo de IA por usuario activo/mes con supuestos concretos (mensajes/mes, tokens, mix Haiku/Sonnet/Opus, cache hit rate) y compararlo contra el ARPU objetivo. Definir cuotas duras por tier para que el free no genere pérdidas; documentar el break-even de IA.
- Agregar sección de QA/observabilidad: suite de tests del motor de amortización con casos conocidos (sistema francés, bola de nieve/avalancha, pago mínimo) validados contra una hoja de cálculo de referencia; pruebas de sincronización con simulación de conflictos; integrar crash reporting y analítica de producto (Mixpanel/PostHog/Firebase) desde la Fase 2 para medir 'tiempo-a-registrar-gasto' y retención D1/D7/D30 reales.
- Definir la política de sincronización con precisión: qué gana en conflicto a nivel de campo, cómo se maneja el mismo usuario en 2 dispositivos, cola de operaciones offline, y reconciliación de saldos (que son derivados — decidir si se sincroniza el saldo o se recalcula desde transacciones). El recálculo desde el log evita corrupción de balance, el bug #1 de la competencia.
- Verificar con Context7/documentación oficial las afirmaciones de versión del backend (Prisma 7, NestJS 11, @prisma/adapter-pg, generator prisma-client) igual que se verificó el stack Flutter, antes de fijar la arquitectura en Fase 7.
- Tratar el caso de datos personales de terceros (deudores/acreedores nombrados): registrar internamente como alias/etiqueta del usuario, sin crear perfiles de terceros, procesar localmente, y NO enviar nombres de terceros a la IA. Consultarlo con el abogado financiero junto al encuadre SFC.
- Especificar el mecanismo de portabilidad: export a CSV/JSON estándar, backup cifrado a Google Drive/iCloud del propio usuario, e import de respaldo tras reinstalar — y ponerlo temprano (no en Fase 10) porque es la promesa de marca central.
- Añadir una sección de GTM y adquisición: ASO en es-CO, contenido educativo sobre la 'trampa del pago mínimo' y deudas informales como gancho SEO/redes, comunidades (Reddit r/Colombia, grupos de finanzas), programa de referidos, y estimar el tráfico necesario para que los afiliados sean rentables.
- Añadir estimación de esfuerzo/recursos por fase y supuesto de equipo (solo dev vs. equipo), con un MVP recortado real: las Fases 0-6 (local-first sin backend) como v1 publicable, dejando backend+IA+sync (7-9) como v2, para acortar time-to-validation del diferenciador.
