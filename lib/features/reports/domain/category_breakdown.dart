import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/transactions/data/transaction_view.dart';

/// Una porción del desglose de gastos por categoría (para el gráfico de torta).
/// Lógica pura: el color es el ARGB guardado de la categoría; el ícono es la
/// clave (se resuelve a IconData en presentación).
class CategorySlice {
  final String name;
  final String iconKey;
  final int color; // ARGB
  final int amount; // pesos (gasto del periodo)

  const CategorySlice({
    required this.name,
    required this.iconKey,
    required this.color,
    required this.amount,
  });
}

/// ARGB gris para los gastos sin categoría (no dependemos de una categoría).
const int kUncategorizedColor = 0xFF9E9E9E;

/// Desglose de **gastos** por categoría de un conjunto de movimientos, de mayor
/// a menor monto. Ignora ingresos. Los gastos sin categoría se agrupan en
/// "Sin categoría". Solo lógica de agregación; el total lo calcula quien lo use.
List<CategorySlice> expenseBreakdown(Iterable<TransactionView> views) {
  const noCat = -1; // clave sentinela para "sin categoría"
  final amounts = <int, int>{};
  final meta = <int, ({String name, String icon, int color})>{};

  for (final v in views) {
    final t = v.transaction;
    if (t.type != TransactionType.expense) continue;
    final id = t.categoryId ?? noCat;
    amounts.update(id, (a) => a + t.amount, ifAbsent: () => t.amount);
    meta[id] ??= v.category != null
        ? (
            name: v.category!.name,
            icon: v.category!.icon,
            color: v.category!.color,
          )
        : (name: 'Sin categoría', icon: 'otros', color: kUncategorizedColor);
  }

  final slices = [
    for (final e in amounts.entries)
      CategorySlice(
        name: meta[e.key]!.name,
        iconKey: meta[e.key]!.icon,
        color: meta[e.key]!.color,
        amount: e.value,
      ),
  ]..sort((a, b) => b.amount.compareTo(a.amount));
  return slices;
}
