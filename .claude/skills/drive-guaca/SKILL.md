---
name: drive-guaca
description: Launch and drive the GUACA Flutter app on an Android emulator deterministically (element-based, not coordinate taps) using integration_test, with host-side PNG screenshots. Use when asked to run, show, screenshot, or visually verify a change in GUACA.
---

# Driver de GUACA (integration_test)

Conduce la app **real** sobre el emulador por **elemento** (texto/llave), no por
coordenadas a ciegas, y deja **capturas PNG en el host**. Reemplaza el viejo
flujo frágil de `adb shell input tap X Y` + sembrar la BD a mano.

## Requisitos

- Un emulador encendido. Si no hay ninguno:
  ```bash
  "$HOME/AppData/Local/Android/Sdk/emulator/emulator.exe" -avd Pixel_8 -no-snapshot-save &
  "$HOME/AppData/Local/Android/Sdk/platform-tools/adb.exe" wait-for-device
  # esperar a sys.boot_completed == 1
  ```
- Saber el device id: `adb devices` (normalmente `emulator-5554`).

## Correr el escenario demo

```bash
flutter drive \
  --driver=test_driver/integration_test.dart \
  --target=integration_test/app_test.dart \
  -d emulator-5554
```

Las capturas caen en **`build/screenshots/`** (`01_inicio.png`,
`02_movimientos.png`, …). Ábrelas con la herramienta Read. `build/` está en
`.gitignore`, así que no ensucian el repo.

## Cómo funciona

- **`integration_test/robot.dart`** — el harness compartido:
  - `seededDemoDatabase()` arma una **BD en memoria** sembrada (3 cuentas, un
    salario, un gasto y 2 transferencias) y marca `tutorial.completed` para que
    el tour no tape la UI.
  - `pumpGuaca(tester, {db})` lanza `GuacaApp` inyectando esa BD vía
    `databaseProvider.overrideWithValue(...)` → estado **determinista** sin tocar
    la BD del dispositivo. Pásale tu propia `db` para otro estado.
  - `shoot(binding, tester, 'nombre')` toma una captura (en Android convierte la
    superficie a imagen **una sola vez** antes de la primera).
  - `goToTab(tester, 'Movimientos')` y `tapText(tester, 'Transfer.')` interactúan
    por texto.
- **`integration_test/app_test.dart`** — el escenario (plantilla editable).
- **`test_driver/integration_test.dart`** — el driver que escribe los PNG en
  `build/screenshots/`.

## Añadir / cambiar un escenario

1. Edita `integration_test/app_test.dart` (o copia el archivo a
   `integration_test/<lo_que_sea>_test.dart`).
2. Usa los helpers del robot: `pumpGuaca`, `goToTab`, `tapText`, `shoot`. Para
   tocar otros widgets, `tester.tap(find.text('...'))` o `find.byIcon(...)` +
   `tester.pumpAndSettle()`.
3. Para otro estado de datos, escribe tu propia BD (mira `seededDemoDatabase`) y
   pásala: `await pumpGuaca(tester, db: miDb)`.
4. Vuelve a correr el `flutter drive` apuntando a tu `--target`.

## Notas / trampas

- Llaves útiles que ya existen en la app: las del tutorial en
  `lib/core/tutorial/tutorial_keys.dart` (`addMovimiento`, `balanceHero`, …).
- Las pestañas viven en un `IndexedStack`: los finders saltan lo *offstage*, así
  que primero `goToTab(...)` y luego busca el widget de esa pestaña.
- `convertFlutterSurfaceToImage()` solo se puede llamar **una vez** por corrida
  (el robot ya lo controla con un flag). Las capturas siguientes reflejan el
  estado actual.
- Esto NO sustituye a `flutter test` (unitarios). Es para **ver** la app y dejar
  evidencia visual; además sirve como E2E si se corre en CI.
