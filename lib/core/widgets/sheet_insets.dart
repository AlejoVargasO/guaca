import 'package:flutter/widgets.dart';

/// Espacio inferior que una hoja modal debe reservar para que sus botones no
/// queden DEBAJO de lo que ocupa la parte baja de la pantalla:
///
/// - el **teclado** (`viewInsets.bottom`), y
/// - la **barra de navegación del sistema** (`padding.bottom`): con
///   edge-to-edge (obligatorio desde targetSdk 35) la app se dibuja bajo los
///   botones de navegación de 3 botones, y el "Archivar cuenta" del formulario
///   quedaba intocable (hallazgo del 1er tester con botones, no gestos).
///
/// `padding.bottom` ya viene descontado cuando el teclado está abierto (el
/// teclado tapa la zona de la barra), así que la SUMA es correcta en ambos
/// estados. Única fuente para TODAS las hojas: el patrón viejo
/// (`viewInsets.bottom` a secas) reaparecería con cada hoja nueva.
double sheetBottomInset(BuildContext context) {
  final media = MediaQuery.of(context);
  return media.viewInsets.bottom + media.padding.bottom;
}
