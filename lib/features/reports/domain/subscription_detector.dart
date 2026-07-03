import 'package:guaca/core/database/tables/categories_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/transactions/data/transaction_view.dart';

/// Un gasto que se repite con pinta de **suscripción** (Oleada 2, slice 5):
/// mismo nombre, monto estable, cadencia ~mensual. La app solo lo *sugiere*
/// ("¿todavía la usas?"); decidir es del usuario (descartable, sin rojo).
class SubscriptionSuspect {
  /// Clave normalizada (minúsculas, espacios colapsados). Es la identidad del
  /// sospechoso: con ella se descarta ("ya la revisé") en UserSettings.
  final String key;

  /// Nombre para mostrar, tal como lo escribió el usuario (la última vez).
  final String name;

  /// Monto típico (mediana de los cobros que calzaron), en pesos.
  final int typicalAmount;

  /// En cuántos meses distintos apareció.
  final int monthsSeen;

  /// Fecha del último cobro visto.
  final DateTime lastSeen;

  const SubscriptionSuspect({
    required this.key,
    required this.name,
    required this.typicalAmount,
    required this.monthsSeen,
    required this.lastSeen,
  });
}

/// Prefijo con el que el motor de recurrencias anota los movimientos que
/// genera (`'Recurrente: Netflix'`). Se limpia para agrupar por el nombre real.
const _recurrentePrefix = 'Recurrente: ';

/// Notas que escribe la propia app en cargos automáticos que NO son
/// suscripciones cancelables por el usuario desde afuera: costos ligados y la
/// cuota de manejo (esa ya se gestiona en la tarjeta).
const _systemNotes = {'4×1000', 'comisión', 'cuota de manejo'};

/// Detecta posibles suscripciones en los movimientos de una ventana multi-mes
/// (pásale ~6 meses). **Heurística local y pura** (testeable sin streams):
///
/// - Agrupa gastos por nombre normalizado (minúsculas, sin acentos, espacios
///   colapsados): `recipientName` si existe; si no, la `note` (quitando el
///   prefijo "Recurrente: " del motor). Sin nombre no hay grupo (degrada con
///   elegancia: recipientName es esparso).
/// - Solo montos **estables**: dentro de ±15% de la mediana del grupo.
/// - Cadencia ~mensual DE VERDAD: ≥ [minMonths] meses DISTINTOS, sin huecos de
///   más de un mes entre avistamientos, y **~1 cobro por mes** (se tolera UN
///   mes con cobro doble por fechas que cruzan el corte; un pago semanal o
///   quincenal NO es una suscripción mensual y su "~$X/mes" mentiría 2-4×,
///   HIGH del review).
/// - Vigente: el último cobro fue en el mes de [now] o en los 2 anteriores
///   (una suscripción que ya no se cobra no es accionable).
///
/// Excluye los micro-gastos ligados (4×1000/comisión), las cuotas de compras a
/// cuotas (ya son un plan visible), la cuota de manejo automática y los gastos
/// de categorías del cubo **necesidades** (arriendo, mercado, pensión: la
/// pregunta "¿todavía la usas?" no aplica — review). Los generados por una
/// regla recurrente SÍ cuentan: que esté registrada no significa que se use
/// ("zombie" es justamente el pago en piloto automático).
///
/// Devuelve los sospechosos ordenados por monto típico (el más caro primero).
List<SubscriptionSuspect> detectSubscriptions(
  Iterable<TransactionView> views, {
  required DateTime now,
  int minMonths = 3,
}) {
  // 1) Agrupar ocurrencias por clave normalizada.
  final groups = <String, List<({DateTime date, int amount, String name})>>{};
  for (final v in views) {
    final tx = v.transaction;
    if (tx.type != TransactionType.expense) continue;
    if (tx.linkedTransactionId != null) continue; // 4×1000/comisión
    if (tx.installmentPurchaseId != null) continue; // cuota de un plan
    if (v.category?.bucket == CategoryBucket.need) continue; // no cancelable
    final raw = _displayName(tx.recipientName, tx.note);
    if (raw == null) continue;
    final key = _normalize(raw);
    if (key.isEmpty || _systemNotes.contains(key)) continue;
    groups
        .putIfAbsent(key, () => [])
        .add((date: tx.date, amount: tx.amount, name: raw));
  }

  // 2) Evaluar cada grupo: monto estable + cadencia mensual + vigencia.
  final result = <SubscriptionSuspect>[];
  final nowMonth = now.year * 12 + (now.month - 1);
  groups.forEach((key, occurrences) {
    final median = _median([for (final o in occurrences) o.amount]);
    if (median <= 0) return;
    final stable = [
      for (final o in occurrences)
        if ((o.amount - median).abs() <= median * 0.15) o,
    ];
    // Meses distintos (índice absoluto año×12+mes) de los cobros estables.
    final months = <int>{
      for (final o in stable) o.date.year * 12 + (o.date.month - 1),
    }.toList()
      ..sort();
    if (months.length < minMonths) return;
    // ~1 cobro por mes: un pago semanal/quincenal (4×/2× por mes) no es una
    // suscripción mensual; se tolera UN mes con doble cobro (p. ej. el 1 y el
    // 31 del mismo mes cuando el ciclo cruza el corte).
    if (stable.length > months.length + 1) return;
    for (var i = 1; i < months.length; i++) {
      if (months[i] - months[i - 1] > 2) return; // hueco de más de un mes
    }
    if (nowMonth - months.last > 2) return; // dejó de cobrarse: no accionable

    stable.sort((a, b) => a.date.compareTo(b.date));
    result.add(SubscriptionSuspect(
      key: key,
      name: stable.last.name,
      typicalAmount: _median([for (final o in stable) o.amount]),
      monthsSeen: months.length,
      lastSeen: stable.last.date,
    ));
  });

  result.sort((a, b) => b.typicalAmount.compareTo(a.typicalAmount));
  return result;
}

/// El nombre con el que se agrupa: `recipientName` manda; si no hay, la nota
/// (sin el prefijo del motor de recurrencias). `null` si no hay nada útil.
String? _displayName(String? recipientName, String? note) {
  final recipient = recipientName?.trim();
  if (recipient != null && recipient.isNotEmpty) return recipient;
  var n = note?.trim();
  if (n == null || n.isEmpty) return null;
  if (n.startsWith(_recurrentePrefix)) {
    n = n.substring(_recurrentePrefix.length).trim();
  }
  return n.isEmpty ? null : n;
}

/// Minúsculas + espacios colapsados + acentos plegados: "Netflix ", "netflix"
/// y "Nétflix" agrupan igual y la clave de descarte es estable aunque el
/// usuario re-teclee el nombre con o sin tilde (review).
String _normalize(String raw) {
  var s = raw.toLowerCase().trim().replaceAll(RegExp(r'\s+'), ' ');
  const folds = {
    'á': 'a', 'é': 'e', 'í': 'i', 'ó': 'o', 'ú': 'u', 'ü': 'u', 'ñ': 'n',
  };
  folds.forEach((from, to) => s = s.replaceAll(from, to));
  return s;
}

int _median(List<int> values) {
  if (values.isEmpty) return 0;
  final sorted = [...values]..sort();
  final mid = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[mid]
      : ((sorted[mid - 1] + sorted[mid]) / 2).round();
}
