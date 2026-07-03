# RELEASE — publicar Guaca en las tiendas

> Guía operativa del fundador. Estado técnico: el repo ya está listo (firma,
> target API 36, íconos, splash, políticas). Lo que sigue son pasos de cuenta
> y consola que solo puede hacer una persona. Verificado contra los requisitos
> vigentes a julio de 2026.

## 0. Lo que ya está hecho en el repo
- **Firma Android**: `android/app/upload-keystore.jks` + `android/key.properties`
  (ambos GITIGNORED). ⚠️ **RESPALDA ESOS DOS ARCHIVOS** (p. ej. en tu gestor de
  contraseñas / disco cifrado): sin ellos no se pueden subir updates (con Play
  App Signing la upload key se puede rotar, pero es un trámite).
- **target/compileSdk 36** (requisito Play para apps nuevas desde 31-ago-2026).
- **AAB firmado**: `flutter build appbundle --release` →
  `build/app/outputs/bundle/release/app-release.aab`.
  ⚠️ Regenera el AAB si el último build es anterior a la **auditoría final**
  (commits `acde1d9..`): incluye `android:allowBackup="false"` (los datos
  financieros NO deben subir a Google Drive vía Auto Backup — coherente con la
  ficha y la política) y los 33 arreglos de la auditoría. Verifícalo en el
  manifest mergeado del AAB si tienes dudas.
- **Sin Auto Backup a propósito** (`allowBackup=false` + `dataExtractionRules`):
  el camino de migración de teléfono es el respaldo JSON de Ajustes. No lo
  reactives sin actualizar `privacidad.html` y la ficha.
- **Identidad**: íconos adaptive+monochrome+iOS, splash, nombre "Guaca"
  (regenerables: `flutter test tool/generate_brand_assets_test.dart` +
  `dart run flutter_launcher_icons` + `dart run flutter_native_splash:create`).
- **Assets de la ficha**: `store/play/` (ícono 512, feature graphic, textos en
  `LISTING.md` con las respuestas exactas de las declaraciones).
- **Sitio + política de privacidad**: `store/web/` — carpeta autocontenida
  lista para **GitHub Pages** (landing + `privacidad.html` + ícono); los pasos
  exactos de publicación están en `store/web/README.md`.
- **Versionado**: `pubspec.yaml` → `version: 1.0.0+1`. Cada subida a Play exige
  `+N` mayor (versionCode); el nombre visible es la parte `1.0.0`.

## 1. Google Play (Android) — pasos del fundador
1. **Cuenta**: play.google.com/console → cuenta personal (US$25 una vez).
   Verificación de identidad (documento) y 2FA. Tarjeta real (no prepago).
2. **Hostear la política**: publica `store/web/` en GitHub Pages (guía en
   `store/web/README.md`) y anota la URL de `privacidad.html`.
3. **Crear la app** (es-CO, "Aplicación", Gratis) y completar:
   - Ficha: textos de `store/play/LISTING.md`, ícono 512, feature graphic,
     capturas (`store/play/screenshots/`, se generan con el emulador).
   - **Data Safety**: "No recopila ni comparte datos" (detalle en LISTING.md).
   - **Funciones financieras**: "Mi app no ofrece funciones financieras".
   - **IARC**: cuestionario → Apto para todos.
   - Público 18+, sin anuncios, URL de privacidad.
4. **Subir el AAB** a **Closed testing** (crea una pista "beta").
   - ⚠️ Requisito de cuentas personales nuevas: **12 testers opted-in durante
     14 días seguidos** antes de poder pedir producción. Recluta 15+ conocidos
     (correo de Google de cada uno) y súmalos a la lista de la pista.
   - Cuenta ~3 semanas reales de este paso. Empieza YA aunque falte pulir.
5. Tras los 14 días: **solicitar acceso a producción** (formulario corto:
   cómo probaste, a quién va dirigida) → crear release de producción.
6. **Play App Signing**: al primer upload, acepta que Google gestione la clave
   de firma (default). La tuya es solo de subida.

## 2. App Store (iOS) — desde Windows, vía nube
No se puede compilar iOS en Windows; el proyecto ya quedó preparado
(`ios/` con bundle `com.guaca.guaca`, nombre, permisos de Face ID, splash,
íconos, `ITSAppUsesNonExemptEncryption=false`). La ruta práctica y barata:

1. **Cuenta**: developer.apple.com → Apple Developer Program (**US$99/año**).
2. **Codemagic** (codemagic.io): plan gratis con **500 min/mes** en Mac Apple
   Silicon, integración Flutter nativa.
   - Conecta el repo (súbelo a GitHub privado si aún no está).
   - En App Store Connect crea la app (bundle `com.guaca.guaca`) y una
     **API key** (Users and Access → Integrations → App Store Connect API).
   - En Codemagic: workflow iOS → "iOS code signing automático" con esa API
     key → build & publish a **TestFlight**.
   - Desde abril de 2026 los uploads exigen **Xcode 26 / SDK iOS 26**: en el
     workflow elige la imagen de build con Xcode 26.x.
   - ⚠️ Pendiente ANTES del primer build: en iOS el directorio Application
     Support (donde vive `guaca.sqlite`) se respalda a **iCloud** por defecto —
     el hermano del Auto Backup de Android que ya se deshabilitó. Excluir la BD
     del respaldo (`isExcludedFromBackup`) o actualizar `privacidad.html`.
3. **App Privacy** en App Store Connect: "Data Not Collected" (no recolectamos
   nada). Rating: cuestionario nuevo → **4+**. Sin cuentas → no aplica el
   requisito de "account deletion".
4. Prueba en TestFlight (puedes invitar iPhones ajenos) → Submit for Review.
   - Nota del review: Guaca no es una "app financiera regulada" (no mueve
     dinero real): es tracker personal. Si el revisor pregunta, esa es la
     respuesta (guideline 3.2.1(viii) no aplica).

## 3. Checklist técnico antes de cada release
- [ ] `flutter analyze` limpio y `flutter test` verde.
- [ ] Subir `version:` en `pubspec.yaml` (siempre `+N` nuevo).
- [ ] `flutter build appbundle --release` y probarlo:
      `bundletool` o instalar el APK release en el emulador.
- [ ] Verificar **16 KB page size** en Play Console → App bundle explorer
      (drift/sqlite3 nativo: con Flutter 3.4x y deps al día ya cumple).
- [ ] Capturas actualizadas si cambió la UI.

## 4. Después del lanzamiento
- Responde reseñas (es-CO) — pesa en el ranking.
- ASO: el título/desc corta ya apuntan a "finanzas personales, deudas, gota a
  gota, presupuesto"; itera con los términos reales de búsqueda de la consola.
- Crashes: Play Console → Android vitals (no requiere SDK). En iOS, Xcode
  Organizer/App Store Connect. Decisión consciente: **cero SDKs de terceros**
  (Sentry/Crashlytics) para sostener "No se recopilan datos" — revisar tras el
  primer mes si hace falta más visibilidad.
- Los errores de Dart que NO tumban el proceso (invisibles para vitals) quedan
  en el **informe de diagnóstico local**: pide al tester/usuario que lo envíe
  desde **Ajustes → Ayuda → Informe de diagnóstico** (solo errores técnicos
  redactados; el archivo no sale del teléfono salvo que él lo envíe). Úsalo
  como flujo estándar durante el closed testing: "¿algo falló? mándame el
  informe".
