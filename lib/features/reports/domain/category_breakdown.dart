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

/// Reparte porcentajes ENTEROS que suman exactamente 100 (método del **resto
/// mayor**): cada valor se redondea hacia abajo y las unidades sobrantes van a
/// los de mayor parte decimal. Evita que la leyenda de la torta sume 99% o 104%.
/// Devuelve la lista en el mismo orden que [values]; vacía si el total es 0.
List<int> largestRemainderPercents(List<int> values) {
  final total = values.fold<int>(0, (a, v) => a + v);
  if (total <= 0) return List<int>.filled(values.length, 0);

  final exact = [for (final v in values) v * 100 / total];
  final floors = [for (final e in exact) e.floor()];
  var remaining = 100 - floors.fold<int>(0, (a, f) => a + f);

  // Índices ordenados por mayor parte fraccionaria; reparte el sobrante ahí.
  final order = [for (var i = 0; i < values.length; i++) i]
    ..sort((a, b) => (exact[b] - floors[b]).compareTo(exact[a] - floors[a]));
  for (var k = 0; k < order.length && remaining > 0; k++, remaining--) {
    floors[order[k]] += 1;
  }
  return floors;
}
