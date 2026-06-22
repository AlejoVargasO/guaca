import 'package:flutter/material.dart';

/// Una "cifra etiquetada": un rótulo pequeño arriba y un valor abajo, en una
/// columna que ocupa su porción de un Row (Expanded). Compartida por el resumen
/// de flujo (FlowFigures) y el encabezado de Presupuesto, para que no se
/// desincronicen.
///
/// Recibe el [text] **ya formateado** (con signo, símbolo, etc.) para no
/// acoplarse a `Money`. Usa `FittedBox` para **reducir** montos largos en vez de
/// truncar dígitos (mismo principio que el número héroe del Dashboard).
class LabeledFigure extends StatelessWidget {
  final String label;
  final String text;
  final Color color;

  const LabeledFigure({
    super.key,
    required this.label,
    required this.text,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        children: [
          Text(label, style: theme.textTheme.labelMedium),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              text,
              style: theme.textTheme.titleSmall
                  ?.copyWith(fontWeight: FontWeight.bold, color: color),
            ),
          ),
        ],
      ),
    );
  }
}
