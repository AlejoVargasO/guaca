import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// GlobalKeys de los elementos que el **tour de bienvenida** resalta. Viven en un
/// provider para que tanto los widgets (que los ATAN con `key:`) como el
/// controlador del tour (que los LEE para enfocar) usen las MISMAS instancias
/// estables. No los recrees: una GlobalKey debe persistir entre rebuilds.
class TutorialKeys {
  /// "Tu dinero" (saldo total) en el Inicio.
  final balanceHero = GlobalKey();

  /// Tarjeta "Primeros pasos" (onboarding guiado) en el Inicio. Transitoria:
  /// si ya no está montada (usuario con datos), el tour salta su paso con la
  /// numeración honesta.
  final firstSteps = GlobalKey();

  /// Tarjeta de flujo del mes en el Inicio.
  final monthFlow = GlobalKey();

  /// Tarjeta del 50/30/20 (cubos necesidades/gustos/ahorro) en el Inicio.
  final buckets = GlobalKey();

  /// Tarjeta del fondo de emergencia en el Inicio.
  final emergencyFund = GlobalKey();

  /// Tarjeta de metas de ahorro en el Inicio.
  final goals = GlobalKey();

  /// FAB "+ Movimiento".
  final addMovimiento = GlobalKey();

  /// Ícono de Reportes en la AppBar del Inicio.
  final reportsButton = GlobalKey();

  /// Ícono de Ajustes en la AppBar del Inicio.
  final settingsButton = GlobalKey();

  /// Tarjeta de "Pagos fijos" (recurrencias y recordatorios) en el Inicio.
  final recurrences = GlobalKey();

  /// La barra de navegación inferior (de ella se derivan las 5 pestañas).
  final navBar = GlobalKey();

  /// Controller del ListView del Inicio: el tour lo usa para volver al tope
  /// antes de medir (un replay con la lista scrolleada dejaba las primeras
  /// anclas sin montar y sus pasos se omitían — auditoría final L25). Vive
  /// aquí porque el Dashboard es permanente (IndexedStack) igual que las keys.
  final dashboardScroll = ScrollController();
}

final tutorialKeysProvider = Provider<TutorialKeys>((ref) => TutorialKeys());

/// Pide re-mostrar el tutorial (p. ej. desde Ajustes, que es otra ruta): cada
/// `request()` incrementa el contador. El [HomeShell] lo escucha y lanza el tour
/// sobre el Inicio una vez que esa ruta vuelve a estar al frente.
class TutorialReplayRequest extends Notifier<int> {
  @override
  int build() => 0;
  void request() => state = state + 1;
}

final tutorialReplayRequestProvider =
    NotifierProvider<TutorialReplayRequest, int>(TutorialReplayRequest.new);
