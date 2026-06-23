import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/categories_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/transactions/data/transaction_view.dart';

/// Modelo de reparto del gasto: el clásico **50/30/20** o el **70/20/10**
/// (mejor para ingresos bajos o informales, donde las necesidades pesan más).
/// Cada preset fija qué fracción del ingreso "se recomienda" para cada cubo.
enum BucketPreset {
  fiftyThirtyTwenty,
  seventyTwentyTen;

  /// Fracción recomendada (0..1) del ingreso para [bucket] según el preset.
  double recommendedFor(CategoryBucket bucket) {
    switch (this) {
      case BucketPreset.fiftyThirtyTwenty:
        return switch (bucket) {
          CategoryBucket.need => 0.50,
          CategoryBucket.want => 0.30,
          CategoryBucket.save => 0.20,
        };
      case BucketPreset.seventyTwentyTen:
        return switch (bucket) {
          CategoryBucket.need => 0.70,
          CategoryBucket.want => 0.20,
          CategoryBucket.save => 0.10,
        };
    }
  }

  /// Etiqueta corta para mostrar el preset elegido (p. ej. "50/30/20").
  String get label => switch (this) {
        BucketPreset.fiftyThirtyTwenty => '50/30/20',
        BucketPreset.seventyTwentyTen => '70/20/10',
      };

  static BucketPreset fromName(String? name) => BucketPreset.values.firstWhere(
        (p) => p.name == name,
        orElse: () => BucketPreset.fiftyThirtyTwenty,
      );
}

/// Nombre amistoso de cada cubo, en español de Colombia.
extension CategoryBucketX on CategoryBucket {
  String get label => switch (this) {
        CategoryBucket.need => 'Necesidades',
        CategoryBucket.want => 'Gustos',
        CategoryBucket.save => 'Ahorro',
      };
}

/// Estado calmado de un cubo frente a su recomendación. A propósito **solo dos
/// estados** (sin rojo): la filosofía es informar, no juzgar. Para necesidades y
/// gustos, pasarse de lo recomendado es "ojo"; para ahorro, quedarse corto es "ojo".
enum BucketLevel { onTarget, attention }

/// Resultado de un cubo: cuánto va, qué fracción del ingreso representa y cómo
/// se compara con lo recomendado por el preset. Lógica pura (sin Flutter).
class BucketSlice {
  final CategoryBucket bucket;
  final int amount; // pesos gastados/ahorrados en el cubo este mes
  final double recommendedFraction; // 0..1 del ingreso

  /// Ingreso del mes (pesos). `null`/0 cuando no se conoce → sin porcentajes.
  final int? income;

  const BucketSlice({
    required this.bucket,
    required this.amount,
    required this.recommendedFraction,
    required this.income,
  });

  bool get hasIncome => income != null && income! > 0;

  /// Fracción real del ingreso (0..∞). `null` si no hay ingreso conocido.
  double? get actualFraction => hasIncome ? amount / income! : null;

  /// Monto recomendado en pesos (`null` sin ingreso).
  int? get recommendedAmount =>
      hasIncome ? (income! * recommendedFraction).round() : null;

  /// Avance de la barra [0..1] = real / recomendado, topado a 1 (el exceso se
  /// comunica con el texto y el color, como en los presupuestos). `null` sin
  /// ingreso o si la recomendación es 0.
  double? get progress {
    final actual = actualFraction;
    if (actual == null || recommendedFraction <= 0) return null;
    final ratio = actual / recommendedFraction;
    return ratio.clamp(0.0, 1.0);
  }

  /// Semáforo calmado. El ahorro es un **piso** (quedarse corto = ojo); las
  /// necesidades y los gustos son **techos** (pasarse = ojo). Sin ingreso, todo
  /// "onTarget" (no juzgamos sin base de cálculo).
  BucketLevel get level {
    final actual = actualFraction;
    if (actual == null) return BucketLevel.onTarget;
    if (bucket == CategoryBucket.save) {
      return actual >= recommendedFraction
          ? BucketLevel.onTarget
          : BucketLevel.attention;
    }
    return actual <= recommendedFraction
        ? BucketLevel.onTarget
        : BucketLevel.attention;
  }
}

/// Reparto del mes en los tres cubos 50/30/20 + lo que quedó sin clasificar.
class BucketReport {
  final BucketSlice needs;
  final BucketSlice wants;
  final BucketSlice savings;

  /// Gasto del mes en categorías **sin** cubo asignado (ni siquiera categoría):
  /// se muestra aparte como invitación a clasificar, no entra en ningún cubo.
  final int unclassified;

  final int? income;
  final BucketPreset preset;

  const BucketReport({
    required this.needs,
    required this.wants,
    required this.savings,
    required this.unclassified,
    required this.income,
    required this.preset,
  });

  bool get hasIncome => income != null && income! > 0;

  /// Los tres cubos en orden de presentación (necesidades, gustos, ahorro).
  List<BucketSlice> get slices => [needs, wants, savings];

  /// ¿Hay algo que mostrar? (algún movimiento clasificado o sin clasificar).
  bool get isEmpty =>
      needs.amount == 0 &&
      wants.amount == 0 &&
      savings.amount == 0 &&
      unclassified == 0;
}

/// Calcula el reparto 50/30/20 del mes a partir de los movimientos ya cargados.
///
/// Reglas (todas locales, sin red):
/// - **Necesidades / Gustos**: suma de los GASTOS cuya categoría tiene ese cubo.
/// - **Ahorro**: gastos con categoría `save` **más** las transferencias cuyo
///   destino es una cuenta de ahorro (mover plata a ahorro ES ahorrar). Se ignora
///   el traslado ahorro→ahorro (solo reacomoda, no es ahorro nuevo).
/// - **Sin clasificar**: gastos sin cubo (incluye los sin categoría).
/// - Ingresos y demás transferencias no entran en ningún cubo.
///
/// El denominador de los porcentajes es [income] (el ingreso mensual estable del
/// usuario, igual que el DTI), no el total del mes: el 50/30/20 reparte el ingreso.
BucketReport computeBucketReport({
  required Iterable<TransactionView> views,
  required int? income,
  required BucketPreset preset,
}) {
  var needs = 0;
  var wants = 0;
  var savings = 0;
  var unclassified = 0;

  for (final v in views) {
    final t = v.transaction;
    switch (t.type) {
      case TransactionType.expense:
        switch (v.category?.bucket) {
          case CategoryBucket.need:
            needs += t.amount;
          case CategoryBucket.want:
            wants += t.amount;
          case CategoryBucket.save:
            savings += t.amount;
          case null:
            unclassified += t.amount;
        }
      case TransactionType.transfer:
        // Mover plata a una cuenta de ahorro cuenta como ahorro, salvo que la
        // fuente también sea ahorro (eso solo reacomoda, no es ahorro nuevo). Un
        // pago de tarjeta es transfer con destino-tarjeta (toAccount NULL) → no
        // entra como ahorro. `account?.type`: el origen siempre es cuenta, pero
        // toleramos NULL por defensa (NULL != ahorro → no afecta).
        if (v.toAccount?.type == AccountType.ahorro &&
            v.account?.type != AccountType.ahorro) {
          savings += t.amount;
        }
      case TransactionType.income:
        break; // los ingresos son el denominador, no un cubo
    }
  }

  BucketSlice sliceFor(CategoryBucket b, int amount) => BucketSlice(
        bucket: b,
        amount: amount,
        recommendedFraction: preset.recommendedFor(b),
        income: income,
      );

  return BucketReport(
    needs: sliceFor(CategoryBucket.need, needs),
    wants: sliceFor(CategoryBucket.want, wants),
    savings: sliceFor(CategoryBucket.save, savings),
    unclassified: unclassified,
    income: income,
    preset: preset,
  );
}

/// Total de gastos del periodo en categorías de cubo "necesidad". Es la base del
/// fondo de emergencia (gastos esenciales × N meses de cobertura).
int needExpenseTotal(Iterable<TransactionView> views) {
  var total = 0;
  for (final v in views) {
    if (v.transaction.type == TransactionType.expense &&
        v.category?.bucket == CategoryBucket.need) {
      total += v.transaction.amount;
    }
  }
  return total;
}
