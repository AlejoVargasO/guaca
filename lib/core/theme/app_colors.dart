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

  /// Ingresos y valores positivos (variante para tema CLARO).
  static const Color income = Color(0xFF2E7D32);

  /// Gastos y valores negativos (variante para tema CLARO).
  static const Color expense = Color(0xFFC62828);

  /// Alertas y advertencias (cerca del presupuesto, tasa de usura, vencimientos).
  static const Color warning = Color(0xFFE8A33D);

  // --- Variantes por brillo (contraste AA en claro y oscuro) ---
  //
  // Los verdes/rojos fijos de marca fallan el mínimo AA (4.5:1) sobre la
  // superficie oscura de M3 (~3.3-3.6:1). En oscuro usamos tonos más claros que
  // dan 8-9:1, igual que ya hacen budget_format/debt_format (hallazgo N16).

  /// Verde de ingreso ajustado al [brightness] de la pantalla.
  static Color incomeFor(Brightness brightness) =>
      brightness == Brightness.dark ? const Color(0xFF81C784) : income;

  /// Rojo de gasto ajustado al [brightness] de la pantalla.
  static Color expenseFor(Brightness brightness) =>
      brightness == Brightness.dark ? const Color(0xFFEF9A9A) : expense;
}
