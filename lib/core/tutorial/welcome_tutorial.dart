import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tutorial_coach_mark/tutorial_coach_mark.dart';

import 'package:guaca/core/navigation/home_tab.dart';
import 'package:guaca/core/tutorial/tutorial_keys.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart'
    show settingsRepositoryProvider;

/// Un paso del tour: a qué elemento apunta y qué dice. (El lado del globo no
/// se declara: se decide midiendo dónde hay más espacio al mostrar el paso.)
class _Step {
  final GlobalKey? key; // objetivo por GlobalKey (hero, FAB, íconos)
  final int? navIndex; // o por posición: ítem de la barra inferior (0..4)
  final String title;
  final String body;
  const _Step({
    this.key,
    this.navIndex,
    required this.title,
    required this.body,
  });
}

/// Tour de bienvenida con coach-marks sobre la UI real del Inicio. Resalta los
/// elementos clave y, para explicar cada sección, apunta a su pestaña en la
/// barra inferior (sin sacar al usuario de la pantalla, que desorienta).
abstract final class WelcomeTutorial {
  /// Al arrancar: si el usuario nunca lo vio, ofrece el tour (Esencial /
  /// Completo / Ahora no). Llamar tras el primer frame del Inicio.
  static Future<void> maybeShowOnLaunch(
    BuildContext context,
    WidgetRef ref,
  ) async {
    final repo = ref.read(settingsRepositoryProvider);
    bool completed;
    try {
      completed = await repo.isTutorialCompleted();
    } catch (_) {
      return; // sin acceso a la BD (p. ej. en tests) no ofrecemos el tour
    }
    if (completed || !context.mounted) return;
    final choice = await _askChoice(context);
    if (choice == null) {
      // "Ahora no": no insistir en cada arranque; queda en Ajustes.
      await repo.setTutorialCompleted(true);
      return;
    }
    if (!context.mounted) return;
    await start(context, ref, full: choice == _Choice.completo);
  }

  /// Re-muestra el tour a pedido (desde Ajustes): siempre pregunta el ritmo,
  /// sin importar si ya se vio antes.
  static Future<void> replay(BuildContext context, WidgetRef ref) async {
    final choice = await _askChoice(context);
    if (choice == null || !context.mounted) return;
    await start(context, ref, full: choice == _Choice.completo);
  }

  /// Inicia el tour (también desde Ajustes con [full] elegido por el usuario).
  ///
  /// Un MINI-TOUR por paso (en vez de un TutorialCoachMark con N objetivos):
  /// es lo que permite scrollear cada ancla a la vista ANTES de enfocarla —
  /// el paquete no lo hace solo, y las tarjetas bajo el fold quedaban con el
  /// foco (y a veces el globo entero) fuera de la pantalla. Además el globo se
  /// ubica del lado con MÁS espacio real, medido en el momento, y con altura
  /// acotada: el "Siguiente" nunca vuelve a quedar por fuera (bug del primer
  /// tester en su teléfono: "flujo del mes" desbordado y el tour atascado).
  static Future<void> start(
    BuildContext context,
    WidgetRef ref, {
    required bool full,
  }) async {
    // El tour vive en el Inicio: garantiza que esa pestaña esté activa para que
    // el hero, el FAB y la barra estén montados y medibles.
    ref.read(homeTabProvider.notifier).select(HomeTab.inicio);
    await SchedulerBinding.instance.endOfFrame;
    if (!context.mounted) return;

    final keys = ref.read(tutorialKeysProvider);
    // Volver al TOPE del Inicio antes de medir: en un replay desde Ajustes con
    // la lista scrolleada, las primeras anclas (héroe, flujo) no estaban
    // montadas y sus pasos se omitían en silencio (auditoría final L25).
    final scroll = keys.dashboardScroll;
    if (scroll.hasClients && scroll.offset > 0) {
      scroll.jumpTo(0);
      await SchedulerBinding.instance.endOfFrame;
      if (!context.mounted) return;
    }
    final steps = full ? _completo(keys) : _esencial(keys);

    // Rectángulo de la barra inferior, para derivar la posición de cada pestaña.
    Rect? navRect;
    final navObj = keys.navBar.currentContext?.findRenderObject();
    if (navObj is RenderBox && navObj.hasSize) {
      navRect = navObj.localToGlobal(Offset.zero) & navObj.size;
    }

    // DOS pasadas: primero qué pasos tienen ancla medible, y la numeración va
    // sobre ESA lista. Si algo queda sin montar, el contador no salta números
    // ("3 de 14" → "7 de 14") ni infla el total, y "¡Listo!" cae en el último
    // globo que de verdad se muestra (auditoría final L25). Un ancla montada
    // pero de tamaño CERO (una tarjeta transitoria oculta, como "Primeros
    // pasos" ya completada) tampoco es enfocable.
    bool mountable(_Step s) {
      final key = s.key;
      if (key == null) return s.navIndex != null && navRect != null;
      final ctx = key.currentContext;
      if (ctx == null) return false;
      final obj = ctx.findRenderObject();
      return obj is RenderBox && obj.hasSize && obj.size.height > 0;
    }

    final visible = <_Step>[
      for (final s in steps)
        if (mountable(s)) s,
    ];
    if (visible.isEmpty) return;

    var finishedOrSkipped = false;
    for (var i = 0; i < visible.length; i++) {
      final s = visible[i];

      // 1) Ancla a la vista: si vive en un scrollable (las tarjetas del
      //    Inicio), scrollearla cerca del tope deja el máximo espacio para el
      //    globo. Para el FAB, los íconos del AppBar y la barra es un no-op.
      final anchorCtx = s.key?.currentContext;
      if (anchorCtx != null) {
        try {
          await Scrollable.ensureVisible(
            anchorCtx,
            alignment: 0.2,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeInOut,
          );
        } catch (_) {}
        await SchedulerBinding.instance.endOfFrame;
      }
      if (!context.mounted) return;

      // 2) Medir DESPUÉS del scroll y armar el objetivo de este paso.
      final target = _targetFor(
        context,
        s,
        navRect: navRect,
        step: i + 1,
        total: visible.length,
      );
      if (target == null) continue; // el ancla se desmontó: sigue el tour

      // 3) Mostrar el mini-tour del paso y esperar a que el usuario avance
      //    (Siguiente / tocar el foco / tocar el velo) o toque "Saltar".
      final advance = Completer<bool>();
      TutorialCoachMark(
        targets: [target],
        colorShadow: const Color(0xFF0B3D2E), // verde muy oscuro (marca)
        opacityShadow: 0.9,
        paddingFocus: 8,
        // Sin pulso: la animación infinita del halo impide que los E2E
        // asienten (pumpAndSettle) y el halo estático se ve igual de bien.
        pulseEnable: false,
        focusAnimationDuration: const Duration(milliseconds: 300),
        unFocusAnimationDuration: const Duration(milliseconds: 150),
        textSkip: 'Saltar',
        textStyleSkip: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w600,
        ),
        onFinish: () {
          if (!advance.isCompleted) advance.complete(true);
        },
        onSkip: () {
          if (!advance.isCompleted) advance.complete(false);
          return true;
        },
      ).show(context: context);
      final keepGoing = await advance.future;
      if (!keepGoing || !context.mounted) {
        finishedOrSkipped = true;
        break;
      }
      if (i == visible.length - 1) finishedOrSkipped = true;
    }

    if (finishedOrSkipped) {
      await ref.read(settingsRepositoryProvider).setTutorialCompleted(true);
    }
  }

  // --- Construcción del objetivo de un paso ---

  static TargetFocus? _targetFor(
    BuildContext context,
    _Step s, {
    required Rect? navRect,
    required int step,
    required int total,
  }) {
    // Rectángulo del ancla: el widget con llave, o la porción de la barra.
    final Rect rect;
    if (s.key != null) {
      final obj = s.key!.currentContext?.findRenderObject();
      if (obj is! RenderBox || !obj.hasSize) return null;
      rect = obj.localToGlobal(Offset.zero) & obj.size;
    } else {
      final itemW = navRect!.width / 5;
      rect = Rect.fromLTWH(
        navRect.left + s.navIndex! * itemW,
        navRect.top,
        itemW,
        navRect.height,
      );
    }

    // El globo va del lado con MÁS espacio, medido con la misma geometría del
    // paquete (el contenido nace en centro ± (0.6·alto + paddingFocus)), y su
    // altura queda acotada a ese espacio: si el texto no cabe (pantalla chica,
    // fuente grande), el cuerpo scrollea y el botón sigue visible.
    final screenH = MediaQuery.of(context).size.height;
    final halo = rect.height * 0.6 + 8; // paddingFocus = 8
    final below = screenH - (rect.center.dy + halo);
    final above = rect.center.dy - halo;
    final align = below >= above ? ContentAlign.bottom : ContentAlign.top;
    final maxHeight = ((align == ContentAlign.bottom ? below : above) - 24)
        .clamp(120.0, 460.0);

    final content = TargetContent(
      align: align,
      builder: (ctx, controller) => _Bubble(
        step: step,
        total: total,
        title: s.title,
        body: s.body,
        isLast: step == total,
        maxHeight: maxHeight,
        // next() con un solo objetivo dispara onFinish del mini-tour.
        onNext: controller.next,
      ),
    );

    if (s.key != null) {
      return TargetFocus(
        identify: 'step-$step',
        keyTarget: s.key,
        shape: ShapeLightFocus.RRect,
        radius: 16,
        // Tocar el velo también avanza (sin este flag, el GestureDetector del
        // velo ni se monta y el callback onClickOverlay jamás dispara).
        enableOverlayTab: true,
        contents: [content],
      );
    }
    return TargetFocus(
      identify: 'step-$step',
      targetPosition: TargetPosition(rect.size, rect.topLeft),
      shape: ShapeLightFocus.RRect,
      radius: 18,
      enableOverlayTab: true,
      contents: [content],
    );
  }

  // --- Guiones ---

  static List<_Step> _esencial(TutorialKeys k) {
    return [
      _Step(
        key: k.balanceHero,
        title: 'Tu dinero',
        body:
            'Lo que tienes en tus cuentas. Si debes algo, debajo aparecen '
            'tus deudas y el neto (cuentas menos deudas): el panorama '
            'completo de un vistazo.',
      ),
      _Step(
        key: k.firstSteps,
        title: 'Primeros pasos',
        body:
            'Tu guía de arranque: crea tu cuenta, anota tu primer movimiento '
            'y pon tu primer tope. Todo lo que hagas queda de verdad — al '
            'marcar los tres, Guaca ya está andando.',
      ),
      _Step(
        key: k.addMovimiento,
        title: 'Registrar es de un toque',
        body:
            'Con “+ Movimiento” anotas un ingreso o un gasto (puedes pagar con '
            'una tarjeta), o una transferencia entre tus cuentas (un retiro, '
            'pagar la tarjeta), en segundos.',
      ),
      const _Step(
        navIndex: 1,
        title: 'Movimientos',
        body:
            'Tu historial, mes a mes. Aquí editas o borras cualquier registro.',
      ),
      const _Step(
        navIndex: 2,
        title: 'Deudas',
        body:
            'Tus créditos y el gota a gota: te muestran el costo real y un '
            'plan para salir.',
      ),
      const _Step(
        navIndex: 3,
        title: 'Presupuesto',
        body:
            'Pon un tope por categoría; el semáforo te avisa antes de pasarte.',
      ),
      const _Step(
        navIndex: 4,
        title: 'Cuentas',
        body:
            'Tu efectivo, banco y billeteras (tus tarjetas viven en Deudas). El '
            'saldo de cada una alimenta “Tu dinero”. Repite este tour cuando '
            'quieras desde Ajustes.',
      ),
    ];
  }

  static List<_Step> _completo(TutorialKeys k) {
    return [
      _Step(
        key: k.balanceHero,
        title: 'Tu dinero',
        body:
            'Lo que tienes en tus cuentas, y debajo tus deudas y el neto '
            '(cuentas menos deudas). Honesto y de un vistazo.',
      ),
      _Step(
        key: k.firstSteps,
        title: 'Primeros pasos',
        body:
            'Tu guía de arranque: crea tu cuenta, anota tu primer movimiento '
            'y pon tu primer tope. Todo lo que hagas queda de verdad — al '
            'marcar los tres, Guaca ya está andando.',
      ),
      _Step(
        key: k.monthFlow,
        title: 'El flujo del mes',
        body:
            'Cuánto entró y cuánto salió este mes, y el neto. Te dice si vas '
            'ahorrando o gastando de más.',
      ),
      _Step(
        key: k.buckets,
        title: 'Tu 50/30/20',
        body:
            'De un vistazo, cómo repartes tu plata: necesidades, gustos y '
            'ahorro, frente a lo recomendado. Clasifícalo dándole un “cubo” a '
            'cada categoría; cámbialo a 70/20/10 en Ajustes si el dinero está '
            'ajustado.',
      ),
      _Step(
        key: k.emergencyFund,
        title: 'Tu fondo de emergencia',
        body:
            'Tu colchón para imprevistos. Lo calculamos solos: tus gastos '
            'esenciales (necesidades) por varios meses. Liga una cuenta de ahorro '
            'y ve tu avance hacia la meta.',
      ),
      _Step(
        key: k.goals,
        title: 'Tus metas de ahorro',
        body:
            'Ahorra para tus sueños (un viaje, el carro, diciembre): pones el '
            'monto y la fecha, ligas una cuenta de ahorro y te decimos cuánto '
            'apartar cada mes.',
      ),
      _Step(
        key: k.recurrences,
        title: 'Pagos que se repiten',
        body:
            'Programa tus pagos e ingresos fijos (arriendo, nómina, '
            'suscripciones) — desde una cuenta o con cargo a tu tarjeta, como '
            'Netflix o los servicios. Te recordamos la fecha —o los anotamos '
            'solos— y te avisamos del corte y del límite de tus tarjetas para '
            'que pagues a tiempo y no pagues intereses.',
      ),
      _Step(
        key: k.addMovimiento,
        title: 'Registrar es de un toque',
        body:
            'Con “+ Movimiento” anotas un ingreso o un gasto (monto, cuenta o '
            'tarjeta, categoría), o una transferencia: un retiro de efectivo o el '
            'pago de la tarjeta, sin inflar tus gastos. En una transferencia puedes '
            'sumar su 4×1000 y la comisión, y ver cuánto te costó.',
      ),
      _Step(
        key: k.reportsButton,
        title: 'Reportes',
        body:
            'Gráficos: tu patrimonio mes a mes (si vas subiendo o bajando), '
            'en qué se va tu plata, tu flujo de varios meses y el avance de tus '
            'deudas. Y caza posibles suscripciones que pagas cada mes, por si '
            'ya no las usas.',
      ),
      const _Step(
        navIndex: 0,
        title: 'Inicio',
        body: 'Siempre vuelves aquí: el resumen de todo.',
      ),
      const _Step(
        navIndex: 1,
        title: 'Movimientos',
        body:
            'Tu historial, mes a mes. Toca cualquiera para editarlo o borrarlo; '
            'navega entre meses con las flechas.',
      ),
      const _Step(
        navIndex: 2,
        title: 'Deudas y la trampa del gota a gota',
        body:
            'Convierte cualquier tasa a Efectiva Anual (¡un 20% mensual son '
            '791% al año!), te alerta si supera la usura, y arma un plan (bola de '
            'nieve o avalancha) para salir. Aquí también registras tus compras a '
            'cuotas y MSI: la cuota cuenta cada mes y ves cuánto te falta. Si tu '
            'tarjeta cobra cuota de manejo, la anotamos sola cada mes. Y en '
            '"Ver pagos" ves cuánto de tus pagos fue capital y cuánto interés '
            '(estimado).',
      ),
      const _Step(
        navIndex: 3,
        title: 'Presupuesto con semáforo',
        body:
            'Verde, amarillo o rojo según lo gastado. Te notifica al cruzar el '
            '85% y el 100% del tope de cada categoría, y lo mismo con el total '
            'de tus "gustos" del mes frente al tope sugerido de tu preset '
            '(cuando la app conoce tu ingreso).',
      ),
      const _Step(
        navIndex: 4,
        title: 'Cuentas',
        body:
            'Tu efectivo, banco, billeteras y CDTs. El saldo de cada una '
            'alimenta “Tu dinero”, y si una cuenta rinde (Nu, un CDT) márcale '
            'su tasa y verás cuánto genera al mes. (Tus tarjetas de crédito '
            'viven en Deudas.)',
      ),
      _Step(
        key: k.settingsButton,
        title: 'Ajustes y este tour',
        body:
            'Aquí editas la usura/UVT (o activas que la usura se actualice '
            'sola por internet), exportas y restauras tu respaldo (para '
            'cambiar de teléfono sin perder nada), bloqueas la app con tu '
            'huella o el PIN del teléfono, y puedes repetir este tutorial '
            'cuando quieras.',
      ),
    ];
  }

  /// Botones APILADOS a ancho completo con jerarquía uniforme (lleno → tonal
  /// → texto): en fila variaban de estilo y se desalineaban con fuente grande
  /// o pantallas angostas (hallazgo del 1er tester).
  static Future<_Choice?> _askChoice(BuildContext context) {
    return showDialog<_Choice>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Te muestro cómo funciona GUACA?'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Un recorrido corto por la app, señalando cada parte. '
              'Elige el ritmo:',
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(_Choice.esencial),
              child: const Text('Esencial · lo básico en 7 pasos'),
            ),
            const SizedBox(height: 8),
            FilledButton.tonal(
              onPressed: () => Navigator.of(ctx).pop(_Choice.completo),
              child: const Text('Completo · todas las funciones'),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Ahora no'),
            ),
          ],
        ),
      ),
    );
  }
}

enum _Choice { esencial, completo }

/// El globo explicativo de cada paso: tarjeta clara sobre el velo oscuro, con
/// título, texto, indicador de progreso y el botón para avanzar. Su altura
/// está acotada al espacio real disponible ([maxHeight]): si el texto no cabe
/// (pantalla chica, fuente del sistema grande), el CUERPO scrollea y el
/// título y el botón "Siguiente" quedan siempre visibles.
class _Bubble extends StatelessWidget {
  final int step;
  final int total;
  final String title;
  final String body;
  final bool isLast;
  final double maxHeight;
  final VoidCallback onNext;

  const _Bubble({
    required this.step,
    required this.total,
    required this.title,
    required this.body,
    required this.isLast,
    required this.maxHeight,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: 320, maxHeight: maxHeight),
      child: Card(
        color: theme.colorScheme.surface,
        elevation: 6,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: theme.textTheme.titleMedium),
              const SizedBox(height: 6),
              Flexible(
                child: SingleChildScrollView(
                  child: Text(body, style: theme.textTheme.bodyMedium),
                ),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '$step de $total',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  FilledButton(
                    onPressed: onNext,
                    child: Text(isLast ? '¡Listo!' : 'Siguiente'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
