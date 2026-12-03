# STACK — GUACA

App de finanzas personales para Colombia. **Local-first, Android primero, offline-total.**
Construida con Flutter. (Investigación de producto en `docs/INVESTIGACION-FUNDACIONAL.md`;
roadmap v2 en `docs/ROADMAP-V2-FLUJOS.md`.)

## Plataforma
- **Flutter / Dart** — SDK Dart `^3.11.4`. Target principal **Android**; iOS pendiente.
- Localización en **español** (`intl`, `flutter_localizations`, locale `es`/`es_CO`).
- Tema claro/oscuro M3 que sigue el sistema (`ThemeMode.system`).

## Dependencias clave (ver `pubspec.yaml` para versiones exactas)
| Paquete | Para qué | Notas |
|---|---|---|
| `flutter_riverpod` ^3 | Estado / inyección | **Sin codegen** (riverpod_generator no compila con el analyzer actual): se usan `Provider`/`StreamProvider`/`Notifier` a mano. |
| `drift` + `drift_flutter` + `drift_dev` ^2.34 | Base de datos local SQLite | Codegen vía `build_runner`. El `.g.dart` **se commitea**. |
| `go_router` ^17 | Routing | Una sola ruta `/`; el resto es `Navigator.push` / bottom sheets (ver ARCHITECTURE). |
| `fl_chart` ^1.2 | Gráficos de Reportes | Envolver gráficos en `Semantics` (no exponen árbol semántico). `.withValues(alpha:)`, no `withOpacity`. |
| `flutter_local_notifications` ^22 | Alertas y recordatorios | Canal `budget_alerts` (inmediato) y `payment_reminders` (`zonedSchedule`). En v22 `show`/`zonedSchedule`/`cancel` usan **parámetros nombrados**. |
| `timezone` | Hora local de recordatorios | Se fija `America/Bogota` (Colombia no tiene DST → sin `flutter_timezone`). |
| `intl` ^0.20 | Formato de moneda/fecha es_CO | Formato de mes con `MaterialLocalizations`, no `DateFormat` capitalizado. |
| `share_plus` ^13 | Exportar CSV/JSON | Respaldo en Ajustes. |
| `tutorial_coach_mark` ^1.3 | Tour de bienvenida | Coach-marks sobre la UI real (ver `lib/core/tutorial/`). |
| `freezed` + `json_serializable` | Modelos inmutables / JSON | Codegen vía `build_runner`. |

## Dev / build
- **Codegen:** `dart run build_runner build --delete-conflicting-outputs` tras tocar tablas Drift
  o modelos Freezed. Se corre **en local** y el resultado (`*.g.dart`, `*.freezed.dart`) se commitea
  (no se genera en CI).
- **Tests:** `flutter test` (unit + widget). E2E con `integration_test` + skill **`drive-guaca`**
  (conduce el emulador por elemento y toma capturas host-side).
- **Lints:** `flutter analyze` debe quedar limpio. `flutter_lints` ^6.
- **APK:** `flutter build apk --debug`.
- **Emulador:** `Pixel_8` AVD subido a 4 GB RAM (el LMK mataba la app con 2 GB).
  `adb` en `%LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe` (ruta por defecto del SDK en Windows).

## Lo que NO hay (todavía)
- Backend / sync / cuentas de usuario / IA (todo eso es **Fase 7**, requiere un backend propio).
  Hoy el dato local **siempre manda**; no hay red en el camino crítico.
