import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/navigation/home_tab.dart';
import 'package:guaca/core/tutorial/tutorial_keys.dart';
import 'package:guaca/core/tutorial/welcome_tutorial.dart';
import 'package:guaca/features/accounts/presentation/accounts_screen.dart';
import 'package:guaca/features/budgets/presentation/budget_screen.dart';
import 'package:guaca/features/dashboard/presentation/dashboard_screen.dart';
import 'package:guaca/features/debts/presentation/debts_screen.dart';
import 'package:guaca/features/reports/presentation/reports_providers.dart';
import 'package:guaca/features/transactions/presentation/transactions_screen.dart';

/// Contenedor principal con la barra de navegación inferior. Mantiene el estado
/// de cada pestaña vivo (IndexedStack) al cambiar entre ellas.
///
/// La pestaña activa se lee de [homeTabProvider], así que otras pantallas
/// (p. ej. los accesos directos del Dashboard) pueden navegar entre pestañas.
///
/// Pantallas y destinos se derivan de [HomeTab] con un `switch` exhaustivo: si
/// se agrega una pestaña al enum, el compilador obliga a cubrirla aquí, y al
/// construir ambas listas iterando `HomeTab.values` no pueden desincronizarse.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> {
  @override
  void initState() {
    super.initState();
    // Tras el primer frame, ofrece el tour de bienvenida si nunca se vio.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) WelcomeTutorial.maybeShowOnLaunch(context, ref);
    });
  }

  @override
  Widget build(BuildContext context) {
    final tab = ref.watch(homeTabProvider);
    final keys = ref.watch(tutorialKeysProvider);

    // Pedido de repetir el tutorial (desde Ajustes): se lanza tras el frame, ya
    // de vuelta en el Inicio (Ajustes se cerró).
    ref.listen<int>(tutorialReplayRequestProvider, (prev, next) {
      if (next == 0) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) WelcomeTutorial.replay(context, ref);
      });
    });

    // Graba el patrimonio neto del mes en curso cada vez que cambia y ya cargó
    // (N36/N37 Etapa 4). Upsert idempotente por mes (el mes en curso queda vivo;
    // los pasados, congelados). Va en el shell —siempre vivo— para no depender de
    // abrir Reportes. La transición null→valor al cargar los streams (en cada
    // arranque) dispara la primera grabación; sin grabar nulos evita un 0 transitorio.
    ref.listen<int?>(recordableNetWorthProvider, (prev, next) {
      if (next == null) return;
      // Accesoria: un fallo de escritura no debe ensuciar el zone error handler ni
      // afectar la pantalla (igual que el motor de recurrencias).
      ref
          .read(netWorthRepositoryProvider)
          .recordSnapshot(DateTime.now(), next)
          .catchError((_) {});
    });

    // El botón Atrás de Android, estando en una sub-pestaña, vuelve a Inicio en
    // vez de cerrar la app (convención de barra inferior). Solo deja salir
    // cuando ya está en Inicio (hallazgo N17).
    return PopScope(
      canPop: tab == HomeTab.inicio,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && tab != HomeTab.inicio) {
          ref.read(homeTabProvider.notifier).select(HomeTab.inicio);
        }
      },
      child: Scaffold(
        body: IndexedStack(
          index: tab.index,
          children: [for (final t in HomeTab.values) _screenFor(t)],
        ),
        // Escala de fuente ACOTADA solo para la barra: con la fuente del
        // sistema grande, "Movimientos"/"Presupuesto" partían la última letra
        // a otro renglón (hallazgo del 1er tester). Las etiquetas de pestaña
        // son ayudas de reconocimiento (el ícono manda y TalkBack anuncia el
        // nombre completo), así que acotar a 1.1 no sacrifica accesibilidad.
        bottomNavigationBar: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.1,
          child: NavigationBar(
            key: keys.navBar,
            selectedIndex: tab.index,
            onDestinationSelected: (i) =>
                ref.read(homeTabProvider.notifier).select(HomeTab.values[i]),
            destinations: [for (final t in HomeTab.values) _destinationFor(t)],
          ),
        ),
      ),
    );
  }

  Widget _screenFor(HomeTab tab) => switch (tab) {
    HomeTab.inicio => const DashboardScreen(),
    HomeTab.movimientos => const TransactionsScreen(),
    HomeTab.deudas => const DebtsScreen(),
    HomeTab.presupuesto => const BudgetScreen(),
    HomeTab.cuentas => const AccountsScreen(),
  };

  NavigationDestination _destinationFor(HomeTab tab) => switch (tab) {
    HomeTab.inicio => const NavigationDestination(
      icon: Icon(Icons.home_outlined),
      selectedIcon: Icon(Icons.home),
      label: 'Inicio',
    ),
    HomeTab.movimientos => const NavigationDestination(
      icon: Icon(Icons.swap_vert_outlined),
      selectedIcon: Icon(Icons.swap_vert),
      label: 'Movimientos',
    ),
    HomeTab.deudas => const NavigationDestination(
      icon: Icon(Icons.credit_card_outlined),
      selectedIcon: Icon(Icons.credit_card),
      label: 'Deudas',
    ),
    HomeTab.presupuesto => const NavigationDestination(
      icon: Icon(Icons.savings_outlined),
      selectedIcon: Icon(Icons.savings),
      label: 'Presupuesto',
    ),
    HomeTab.cuentas => const NavigationDestination(
      icon: Icon(Icons.account_balance_wallet_outlined),
      selectedIcon: Icon(Icons.account_balance_wallet),
      label: 'Cuentas',
    ),
  };
}
