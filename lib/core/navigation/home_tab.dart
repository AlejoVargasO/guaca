import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Las pestañas principales de la app, en el orden en que aparecen en la barra
/// inferior. El `index` de cada valor es la posición que ocupa.
enum HomeTab { inicio, movimientos, deudas, presupuesto, cuentas }

/// Controla qué pestaña está seleccionada en el [HomeShell].
///
/// Vive en un provider (en vez de en el `State` de la pantalla) para que
/// cualquier widget —por ejemplo, un botón "Ver todas" del Dashboard— pueda
/// cambiar de pestaña sin acoplarse a la implementación de la barra.
class HomeTabController extends Notifier<HomeTab> {
  @override
  HomeTab build() => HomeTab.inicio;

  void select(HomeTab tab) => state = tab;
}

final homeTabProvider =
    NotifierProvider<HomeTabController, HomeTab>(HomeTabController.new);
