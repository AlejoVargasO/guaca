import 'package:flutter/material.dart';

/// Navegador de mes: « mes anterior · Mes Año · mes siguiente ». Compartido por
/// las pantallas que se ven "por mes" (Movimientos, Presupuesto), para que el
/// gesto y el aspecto sean idénticos.
class MonthNavigator extends StatelessWidget {
  final DateTime month;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  /// Si es `false`, la flecha "›" se deshabilita (p. ej. ya estás en el mes en
  /// curso y no tiene sentido avanzar al futuro).
  final bool canGoNext;

  const MonthNavigator({
    super.key,
    required this.month,
    required this.onPrevious,
    required this.onNext,
    this.canGoNext = true,
  });

  @override
  Widget build(BuildContext context) {
    final label = MaterialLocalizations.of(context).formatMonthYear(month);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IconButton(
            tooltip: 'Mes anterior',
            onPressed: onPrevious,
            icon: const Icon(Icons.chevron_left),
          ),
          Text(label, style: Theme.of(context).textTheme.titleMedium),
          IconButton(
            tooltip: canGoNext ? 'Mes siguiente' : null,
            onPressed: canGoNext ? onNext : null,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }
}
