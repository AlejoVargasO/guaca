import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/notifications/notification_providers.dart';
import 'core/router/app_router.dart';
import 'core/theme/app_theme.dart';

void main() {
  // ProviderScope es la raíz de Riverpod: habilita los providers en toda la app.
  runApp(const ProviderScope(child: GuacaApp()));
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
    // Inicializa notificaciones y pide permiso (Android 13+) tras el primer frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(notificationServiceProvider).requestPermission();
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
      routerConfig: router,
    );
  }
}
