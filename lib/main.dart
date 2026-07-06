import 'dart:async';
import 'dart:developer' as developer;
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:in_app_update/in_app_update.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:timezone/data/latest.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import 'core/diagnostics/diagnostic_log.dart';
import 'core/diagnostics/diagnostic_providers.dart';
import 'core/notifications/notification_providers.dart';
import 'core/router/app_router.dart';
import 'core/security/app_lock.dart';
import 'core/theme/app_theme.dart';
import 'features/recurring/presentation/recurring_providers.dart';
import 'features/settings/data/backup_service.dart' show BackupService;
import 'features/settings/presentation/settings_providers.dart'
    show ratesUpdateServiceProvider;

void main() {
  // Informe de diagnóstico LOCAL: los errores capturados abajo se persisten
  // para que el usuario pueda enviarlos a mano desde Ajustes → Ayuda. Se crea
  // fuera de la zona (su construcción es pura; los loaders son lazy porque el
  // binding aún no existe) para que el handler de zona también lo alcance.
  final diagnosticLog = DiagnosticLog(
    getApplicationSupportDirectory,
    versionLoader: () => PackageInfo.fromPlatform().then(
      (info) => '${info.version}+${info.buildNumber}',
    ),
  );
  // Captura central de errores no atrapados (build, gestos, futures) para que un
  // fallo en release no deje pantalla en blanco sin rastro y todo error tenga un
  // único punto de registro (hallazgo N48).
  runZonedGuarded(
    () {
      WidgetsFlutterBinding.ensureInitialized();
      FlutterError.onError = (details) {
        FlutterError.presentError(details);
        developer.log(
          'FlutterError no atrapado',
          name: 'guaca',
          error: details.exception,
          stackTrace: details.stack,
        );
        unawaited(
          diagnosticLog.record(
            details.exception,
            details.stack,
            source: 'flutter',
          ),
        );
      };
      WidgetsBinding.instance.platformDispatcher.onError = (error, stack) {
        developer.log(
          'Error de plataforma no atrapado',
          name: 'guaca',
          error: error,
          stackTrace: stack,
        );
        unawaited(diagnosticLog.record(error, stack, source: 'plataforma'));
        return true; // lo dimos por manejado (registrado)
      };
      // ProviderScope es la raíz de Riverpod: habilita los providers en toda la app.
      runApp(
        ProviderScope(
          observers: [DiagnosticProviderObserver(diagnosticLog)],
          overrides: [diagnosticLogProvider.overrideWithValue(diagnosticLog)],
          child: const GuacaApp(),
        ),
      );
    },
    (error, stack) {
      developer.log(
        'Error no atrapado en la zona raíz',
        name: 'guaca',
        error: error,
        stackTrace: stack,
      );
      unawaited(diagnosticLog.record(error, stack, source: 'zona raíz'));
    },
  );
}

/// Raíz de la aplicación Guaca.
class GuacaApp extends ConsumerStatefulWidget {
  const GuacaApp({super.key});

  @override
  ConsumerState<GuacaApp> createState() => _GuacaAppState();
}

class _GuacaAppState extends ConsumerState<GuacaApp> {
  @override
  void initState() {
    super.initState();
    // Inicializa notificaciones y pide permiso (Android 13+) tras el primer
    // frame. El permiso es accesorio: un fallo del plugin (OEM sin soporte,
    // MissingPluginException) NO debe romper el arranque (hallazgo N48).
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // Aviso de actualización (Play in-app updates, pedido del fundador): si
      // hay versión nueva en la tienda, GOOGLE PLAY muestra su flujo de
      // actualización a pantalla completa antes de seguir usando la app. Es el
      // mecanismo oficial de Play Services (el mismo que ya auto-actualiza
      // apps): sin servidores nuestros ni cambio de Data Safety. Accesorio y
      // silencioso: en debug, emulador o instalación por fuera de Play la
      // consulta falla y no pasa nada.
      if (!kIsWeb && Platform.isAndroid) {
        try {
          final info = await InAppUpdate.checkForUpdate();
          if (info.updateAvailability == UpdateAvailability.updateAvailable &&
              info.immediateUpdateAllowed) {
            await InAppUpdate.performImmediateUpdate();
          }
        } catch (e) {
          developer.log(
            'Sin chequeo de actualización de Play',
            name: 'guaca',
            error: e,
          );
        }
      }
      // Zona horaria de Colombia (sin horario de verano) para agendar los
      // recordatorios a la hora correcta. Debe ir antes de programar.
      try {
        tz_data.initializeTimeZones();
        tz.setLocalLocation(tz.getLocation('America/Bogota'));
      } catch (e, s) {
        developer.log(
          'No se pudo inicializar la zona horaria',
          name: 'guaca',
          error: e,
          stackTrace: s,
        );
      }
      try {
        await ref.read(notificationServiceProvider).requestPermission();
      } catch (e, s) {
        developer.log(
          'No se pudo pedir permiso de notificaciones',
          name: 'guaca',
          error: e,
          stackTrace: s,
        );
      }
      // Motor de recurrencias: auto-registra lo vencido y (re)agenda los
      // recordatorios. Accesorio: un fallo aquí NO debe romper el arranque.
      // (Guard de restauración: no aplica en el boot — la app arranca sin
      // restore en vuelo — pero se respeta por simetría con el resume.)
      if (BackupService.restoreInFlight) return;
      try {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        await ref
            .read(recurringEngineServiceProvider)
            .runDueAutoRegistrations(today: today);
        await ref.read(cardFeeServiceProvider).chargeDueCardFees(today: today);
        await ref
            .read(paymentReminderServiceProvider)
            .refreshSchedule(now: DateTime.now());
      } catch (e, s) {
        developer.log(
          'No se pudo correr el motor de recurrencias',
          name: 'guaca',
          error: e,
          stackTrace: s,
        );
      }
      // Tasas de usura por internet: SOLO si el usuario activó el opt-in en
      // Ajustes, máx. 1 intento/día. Accesorio y silencioso: nunca afecta el
      // arranque ni requiere red.
      try {
        await ref.read(ratesUpdateServiceProvider).maybeAutoUpdate();
      } catch (e, s) {
        developer.log(
          'No se pudo actualizar las tasas',
          name: 'guaca',
          error: e,
          stackTrace: s,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);

    return MaterialApp.router(
      title: 'Guaca',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: ThemeMode.system, // sigue el modo claro/oscuro del teléfono
      locale: const Locale('es'),
      supportedLocales: const [Locale('es'), Locale('en')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      // Compuerta del bloqueo de app (huella/PIN): envuelve TODAS las rutas;
      // cubre el contenido al arrancar y al volver de segundo plano.
      builder: (context, child) =>
          AppLockGate(child: child ?? const SizedBox.shrink()),
      routerConfig: router,
    );
  }
}
