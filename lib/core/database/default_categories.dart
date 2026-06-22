import 'tables/categories_table.dart';

/// Datos planos de una categoría por defecto (sin depender del código generado
/// de Drift, para evitar imports circulares con app_database).
class DefaultCategory {
  final String name;
  final CategoryKind kind;
  final String icon;
  final int color;

  const DefaultCategory(this.name, this.kind, this.icon, this.color);
}

/// Catálogo de categorías sembradas al primer arranque: 12 de gasto + 8 de
/// ingreso, pensadas para el día a día en Colombia.
const List<DefaultCategory> kDefaultCategories = [
  // --- Gastos ---
  DefaultCategory('Mercado', CategoryKind.expense, 'mercado', 0xFF43A047),
  DefaultCategory('Restaurantes', CategoryKind.expense, 'restaurante', 0xFFFB8C00),
  DefaultCategory('Transporte', CategoryKind.expense, 'transporte', 0xFF1E88E5),
  DefaultCategory('Arriendo', CategoryKind.expense, 'arriendo', 0xFF6D4C41),
  DefaultCategory('Servicios', CategoryKind.expense, 'servicios', 0xFF00897B),
  DefaultCategory('Salud', CategoryKind.expense, 'salud', 0xFFE53935),
  DefaultCategory('Educación', CategoryKind.expense, 'educacion', 0xFF3949AB),
  DefaultCategory('Entretenimiento', CategoryKind.expense, 'entretenimiento', 0xFF8E24AA),
  DefaultCategory('Ropa', CategoryKind.expense, 'ropa', 0xFFD81B60),
  DefaultCategory('Suscripciones', CategoryKind.expense, 'suscripciones', 0xFF00ACC1),
  DefaultCategory('Mascotas', CategoryKind.expense, 'mascotas', 0xFFFFB300),
  DefaultCategory('Otros', CategoryKind.expense, 'otros', 0xFF546E7A),
  // --- Ingresos ---
  DefaultCategory('Salario', CategoryKind.income, 'salario', 0xFF2E7D32),
  DefaultCategory('Negocio', CategoryKind.income, 'negocio', 0xFF00897B),
  DefaultCategory('Freelance', CategoryKind.income, 'freelance', 0xFF1565C0),
  DefaultCategory('Arriendos', CategoryKind.income, 'renta', 0xFF6D4C41),
  DefaultCategory('Inversiones', CategoryKind.income, 'inversiones', 0xFF5E35B1),
  DefaultCategory('Bonos', CategoryKind.income, 'bonos', 0xFFFFA000),
  DefaultCategory('Regalos', CategoryKind.income, 'regalos', 0xFFD81B60),
  DefaultCategory('Otros', CategoryKind.income, 'otros', 0xFF546E7A),
];
