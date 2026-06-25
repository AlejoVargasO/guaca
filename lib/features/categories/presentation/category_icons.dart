import 'package:flutter/material.dart';

/// Mapa de clave de ícono → IconData. Usamos claves (no codepoints) y valores
/// `const` para no romper el tree-shaking de íconos al compilar.
const Map<String, IconData> kCategoryIcons = {
  // Gastos
  'mercado': Icons.shopping_cart_outlined,
  'restaurante': Icons.restaurant_outlined,
  'transporte': Icons.directions_bus_outlined,
  'arriendo': Icons.home_outlined,
  'servicios': Icons.bolt_outlined,
  'salud': Icons.local_hospital_outlined,
  'educacion': Icons.school_outlined,
  'entretenimiento': Icons.movie_outlined,
  'ropa': Icons.checkroom_outlined,
  'suscripciones': Icons.subscriptions_outlined,
  'mascotas': Icons.pets_outlined,
  'comisiones': Icons.receipt_long_outlined,
  // Ingresos
  'salario': Icons.payments_outlined,
  'negocio': Icons.storefront_outlined,
  'freelance': Icons.laptop_mac_outlined,
  'renta': Icons.apartment_outlined,
  'inversiones': Icons.trending_up_outlined,
  'bonos': Icons.workspace_premium_outlined,
  'regalos': Icons.card_giftcard_outlined,
  // Genérico
  'otros': Icons.category_outlined,
};

/// Ícono para una clave, con respaldo genérico si no existe.
IconData categoryIcon(String key) =>
    kCategoryIcons[key] ?? Icons.category_outlined;
