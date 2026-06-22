import 'package:flutter/material.dart';

/// Paleta de marca de Guaca y colores semánticos de finanzas.
///
/// `AppColors.brand` es la **semilla** del tema: Material 3 genera el resto de
/// la paleta a partir de ella. Los colores semánticos (ingreso/gasto/alerta) se
/// usan de forma explícita donde el significado importa.
abstract final class AppColors {
  // --- Marca ---

  /// Verde esmeralda: crecimiento, dinero, confianza. Semilla del tema.
  static const Color brand = Color(0xFF087443);

  /// Dorado "guaca": el toque de tesoro. Acento cálido de la marca.
  static const Color gold = Color(0xFFE8A33D);

  // --- Semánticos de finanzas ---

  /// Ingresos y valores positivos.
  static const Color income = Color(0xFF2E7D32);

  /// Gastos y valores negativos.
  static const Color expense = Color(0xFFC62828);

  /// Alertas y advertencias (cerca del presupuesto, tasa de usura, vencimientos).
  static const Color warning = Color(0xFFE8A33D);
}
