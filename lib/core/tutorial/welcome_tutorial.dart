import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:tutorial_coach_mark/tutorial_coach_mark.dart';

import 'package:guaca/core/navigation/home_tab.dart';
import 'package:guaca/core/tutorial/tutorial_keys.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart'
    show settingsRepositoryProvider;

/// Un paso del tour: a qué elemento apunta y qué dice.
class _Step {
  final GlobalKey? key; // objetivo por GlobalKey (hero, FAB, íconos)
  final int? navIndex; // o por posición: ítem de la barra inferior (0..4)
  final ContentAlign align;
  final String title;
  final String body;
  const _Step({
    this.key,
    this.navIndex,
    required this.align,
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
      BuildContext context, WidgetRef ref) async {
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
    final targets = _buildTargets(context, keys, steps);
    if (targets.isEmpty) return;

    Future<void> markDone() =>
        ref.read(settingsRepositoryProvider).setTutorialCompleted(true);

    late final TutorialCoachMark tutorial;
    tutorial = TutorialCoachMark(
      targets: targets,
      colorShadow: const Color(0xFF0B3D2E), // verde muy oscuro (marca)
      opacityShadow: 0.9,
      paddingFocus: 8,
      textSkip: 'Saltar',
      textStyleSkip: const TextStyle(
        color: Colors.white,
        fontWeight: FontWeight.w600,
      ),
      onClickOverlay: (_) => tutorial.next(), // tocar fuera también avanza
      onFinish: markDone,
      onSkip: () {
        markDone();
        return true;
      },
    );
    tutorial.show(context: context);
  }

  // --- Construcción de objetivos ---

  static List<TargetFocus> _buildTargets(
    BuildContext context,
    TutorialKeys keys,
    List<_Step> steps,
  ) {
    // Rectángulo de la barra inferior, para derivar la posición de cada pestaña.
    Rect? navRect;
    final navCtx = keys.navBar.currentContext;
    final navObj = navCtx?.findRenderObject();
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

    final targets = <TargetFocus>[];
    for (var i = 0; i < visible.length; i++) {
      final s = visible[i];
      final isLast = i == visible.length - 1;
      final content = TargetContent(
        align: s.align,
        builder: (ctx, controller) => _Bubble(
          step: i + 1,
          total: visible.length,
          title: s.title,
          body: s.body,
          isLast: isLast,
          // next() en el último objetivo dispara onFinish y cierra el tour.
          onNext: controller.next,
        ),
      );

      if (s.key != null) {
        targets.add(TargetFocus(
          identify: 'step-$i',
          keyTarget: s.key,
          shape: ShapeLightFocus.RRect,
          radius: 16,
          contents: [content],
        ));
      } else {
        final itemW = navRect!.width / 5;
        final rect = Rect.fromLTWH(
          navRect.left + s.navIndex! * itemW,
          navRect.top,
          itemW,
          navRect.height,
        );
        targets.add(TargetFocus(
          identify: 'step-$i',
          targetPosition: TargetPosition(rect.size, rect.topLeft),
          shape: ShapeLightFocus.RRect,
          radius: 18,
          contents: [content],
        ));
      }
    }
    return targets;
  }

  // --- Guiones ---

  static List<_Step> _esencial(TutorialKeys k) {
    return [
      _Step(
        key: k.balanceHero,
        align: ContentAlign.bottom,
        title: 'Tu dinero',
        body: 'Tu saldo total: tus cuentas suman y las deudas de tus tarjetas y '
            'créditos restan. El número que importa de un vistazo.',
      ),
      _Step(
        key: k.firstSteps,
        align: ContentAlign.bottom,
        title: 'Primeros pasos',
        body: 'Tu guía de arranque: crea tu cuenta, anota tu primer movimiento '
            'y pon tu primer tope. Todo lo que hagas queda de verdad — al '
            'marcar los tres, Guaca ya está andando.',
      ),
      _Step(
        key: k.addMovimiento,
        align: ContentAlign.top,
        title: 'Registrar es de un toque',
        body: 'Con “+ Movimiento” anotas un ingreso o un gasto (puedes pagar con '
            'una tarjeta), o una transferencia entre tus cuentas (un retiro, '
            'pagar la tarjeta), en segundos.',
      ),
      const _Step(
        navIndex: 1,
        align: ContentAlign.top,
        title: 'Movimientos',
        body: 'Tu historial, mes a mes. Aquí editas o borras cualquier registro.',
      ),
      const _Step(
        navIndex: 2,
        align: ContentAlign.top,
        title: 'Deudas',
        body: 'Tus créditos y el gota a gota: te muestran el costo real y un '
            'plan para salir.',
      ),
      const _Step(
        navIndex: 3,
        align: ContentAlign.top,
        title: 'Presupuesto',
        body: 'Pon un tope por categoría; el semáforo te avisa antes de pasarte.',
      ),
      const _Step(
        navIndex: 4,
        align: ContentAlign.top,
        title: 'Cuentas',
        body: 'Tu efectivo, banco y billeteras (tus tarjetas viven en Deudas). El '
            'saldo de cada una alimenta “Tu dinero”. Repite este tour cuando '
            'quieras desde Ajustes.',
      ),
    ];
  }

  static List<_Step> _completo(TutorialKeys k) {
    return [
      _Step(
        key: k.balanceHero,
        align: ContentAlign.bottom,
        title: 'Tu dinero',
        body: 'Tu saldo total: tus cuentas suman y las deudas de tus tarjetas y '
            'créditos restan. Un solo número honesto.',
      ),
      _Step(
        key: k.firstSteps,
        align: ContentAlign.bottom,
        title: 'Primeros pasos',
        body: 'Tu guía de arranque: crea tu cuenta, anota tu primer movimiento '
            'y pon tu primer tope. Todo lo que hagas queda de verdad — al '
            'marcar los tres, Guaca ya está andando.',
      ),
      _Step(
        key: k.monthFlow,
        align: ContentAlign.bottom,
        title: 'El flujo del mes',
        body: 'Cuánto entró y cuánto salió este mes, y el neto. Te dice si vas '
            'ahorrando o gastando de más.',
      ),
      _Step(
        key: k.buckets,
        align: ContentAlign.bottom,
        title: 'Tu 50/30/20',
        body: 'De un vistazo, cómo repartes tu plata: necesidades, gustos y '
            'ahorro, frente a lo recomendado. Clasifícalo dándole un “cubo” a '
            'cada categoría; cámbialo a 70/20/10 en Ajustes si el dinero está '
            'ajustado.',
      ),
      _Step(
        key: k.emergencyFund,
        align: ContentAlign.bottom,
        title: 'Tu fondo de emergencia',
        body: 'Tu colchón para imprevistos. Lo calculamos solos: tus gastos '
            'esenciales (necesidades) por varios meses. Liga una cuenta de ahorro '
            'y ve tu avance hacia la meta.',
      ),
      _Step(
        key: k.goals,
        align: ContentAlign.bottom,
        title: 'Tus metas de ahorro',
        body: 'Ahorra para tus sueños (un viaje, el carro, diciembre): pones el '
            'monto y la fecha, ligas una cuenta de ahorro y te decimos cuánto '
            'apartar cada mes.',
      ),
      _Step(
        key: k.recurrences,
        align: ContentAlign.top,
        title: 'Pagos que se repiten',
        body: 'Programa tus pagos e ingresos fijos (arriendo, nómina, '
            'suscripciones): te recordamos la fecha —o los anotamos solos— y te '
            'avisamos del corte y del límite de tus tarjetas para que pagues el '
            'total a tiempo y no pagues intereses.',
      ),
      _Step(
        key: k.addMovimiento,
        align: ContentAlign.top,
        title: 'Registrar es de un toque',
        body: 'Con “+ Movimiento” anotas un ingreso o un gasto (monto, cuenta o '
            'tarjeta, categoría), o una transferencia: un retiro de efectivo o el '
            'pago de la tarjeta, sin inflar tus gastos. En una transferencia puedes '
            'sumar su 4×1000 y la comisión, y ver cuánto te costó.',
      ),
      _Step(
        key: k.reportsButton,
        align: ContentAlign.bottom,
        title: 'Reportes',
        body: 'Gráficos: tu patrimonio mes a mes (si vas subiendo o bajando), '
            'en qué se va tu plata, tu flujo de varios meses y el avance de tus '
            'deudas. Y caza posibles suscripciones que pagas cada mes, por si '
            'ya no las usas.',
      ),
      const _Step(
        navIndex: 0,
        align: ContentAlign.top,
        title: 'Inicio',
        body: 'Siempre vuelves aquí: el resumen de todo.',
      ),
      const _Step(
        navIndex: 1,
        align: ContentAlign.top,
        title: 'Movimientos',
        body: 'Tu historial, mes a mes. Toca cualquiera para editarlo o borrarlo; '
            'navega entre meses con las flechas.',
      ),
      const _Step(
        navIndex: 2,
        align: ContentAlign.top,
        title: 'Deudas y la trampa del gota a gota',
        body: 'Convierte cualquier tasa a Efectiva Anual (¡un 20% mensual son '
            '791% al año!), te alerta si supera la usura, y arma un plan (bola de '
            'nieve o avalancha) para salir. Aquí también registras tus compras a '
            'cuotas y MSI: la cuota cuenta cada mes y ves cuánto te falta. Si tu '
            'tarjeta cobra cuota de manejo, la anotamos sola cada mes. Y en '
            '"Ver pagos" ves cuánto de tus pagos fue capital y cuánto interés '
            '(estimado).',
      ),
      const _Step(
        navIndex: 3,
        align: ContentAlign.top,
        title: 'Presupuesto con semáforo',
        body: 'Verde, amarillo o rojo según lo gastado. Te notifica al cruzar el '
            '85% y el 100% del tope de cada categoría, y lo mismo con el total '
            'de tus "gustos" del mes frente al tope sugerido de tu preset '
            '(cuando la app conoce tu ingreso).',
      ),
      const _Step(
        navIndex: 4,
        align: ContentAlign.top,
        title: 'Cuentas',
        body: 'Tu efectivo, banco y billeteras. El saldo de cada una alimenta “Tu '
            'dinero”. (Tus tarjetas de crédito viven en Deudas.)',
      ),
      _Step(
        key: k.settingsButton,
        align: ContentAlign.bottom,
        title: 'Ajustes y este tour',
        body: 'Aquí editas la usura/UVT, exportas y restauras tu respaldo (para '
            'cambiar de teléfono sin perder nada), bloqueas la app con tu '
            'huella o el PIN del teléfono, y puedes repetir este tutorial '
            'cuando quieras.',
      ),
    ];
  }

  static Future<_Choice?> _askChoice(BuildContext context) {
    return showDialog<_Choice>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Te muestro cómo funciona GUACA?'),
        content: const Text(
          'Un recorrido corto por la app, señalando cada parte. Elige el ritmo:',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Ahora no'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.of(ctx).pop(_Choice.completo),
            child: const Text('Completo'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(_Choice.esencial),
            child: const Text('Esencial'),
          ),
        ],
      ),
    );
  }
}

enum _Choice { esencial, completo }

/// El globo explicativo de cada paso: tarjeta clara sobre el velo oscuro, con
/// título, texto, indicador de progreso y el botón para avanzar.
class _Bubble extends StatelessWidget {
  final int step;
  final int total;
  final String title;
  final String body;
  final bool isLast;
  final VoidCallback onNext;

  const _Bubble({
    required this.step,
    required this.total,
    required this.title,
    required this.body,
    required this.isLast,
    required this.onNext,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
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
              Text(body, style: theme.textTheme.bodyMedium),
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
