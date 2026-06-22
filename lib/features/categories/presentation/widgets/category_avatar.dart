import 'package:flutter/material.dart';
import 'package:guaca/features/categories/presentation/category_icons.dart';

/// Avatar redondo de una categoría: el ícono de la categoría sobre un círculo
/// tenue de su color. Centraliza "cómo se ve una categoría" en un solo sitio
/// (espejo de `AccountAvatar` para cuentas), para que las filas de movimientos,
/// de presupuesto y el formulario no diverjan.
class CategoryAvatar extends StatelessWidget {
  final int colorArgb;
  final String iconKey;
  final double radius;
  final double iconSize;

  const CategoryAvatar({
    super.key,
    required this.colorArgb,
    required this.iconKey,
    this.radius = 20,
    this.iconSize = 24,
  });

  @override
  Widget build(BuildContext context) {
    final color = Color(colorArgb);
    return CircleAvatar(
      radius: radius,
      backgroundColor: color.withValues(alpha: 0.15),
      child: Icon(categoryIcon(iconKey), size: iconSize, color: color),
    );
  }
}
