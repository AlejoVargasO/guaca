import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../navigation/home_shell.dart';

/// Configuración de navegación de Guaca (go_router), expuesta como provider
/// para que en el futuro pueda reaccionar a estado (p. ej. redirigir al login
/// o al bloqueo por PIN según la sesión).
final routerProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        name: 'home',
        builder: (context, state) => const HomeShell(),
      ),
    ],
  );
});
