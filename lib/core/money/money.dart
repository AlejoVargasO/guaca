import 'package:intl/intl.dart';

/// Representa un valor monetario en **pesos colombianos (COP)**.
///
/// Reglas de oro de esta clase (por qué existe):
///
/// 1. **Nunca usamos `double` para dinero.** Los `double` son binarios y no
///    pueden representar exactamente valores decimales (p. ej. 0.1 + 0.2 != 0.3).
///    En una app financiera eso produce errores de redondeo inaceptables. Por eso
///    guardamos el monto como un **entero** (`int`).
///
/// 2. **La unidad es el peso entero**, no el centavo. El COP no usa centavos en
///    circulación (la moneda más pequeña es de $50), así que un `int` de pesos es
///    la representación natural y suficiente. Cuando un cálculo de intereses
///    produzca fracciones, se redondea al peso en el momento de registrarlo.
///
/// 3. Es un **value object inmutable**: dos `Money` con el mismo valor son iguales,
///    y las operaciones devuelven instancias nuevas en vez de mutar.
class Money implements Comparable<Money> {
  /// Monto en pesos colombianos enteros. Puede ser negativo (p. ej. un gasto).
  final int pesos;

  const Money(this.pesos);

  /// Cero pesos. Útil como valor inicial de saldos y acumuladores.
  static const Money zero = Money(0);

  // --- Aritmética (siempre devuelve un Money nuevo) ---

  Money operator +(Money other) => Money(pesos + other.pesos);
  Money operator -(Money other) => Money(pesos - other.pesos);

  /// Negación: convierte un ingreso en su equivalente negativo y viceversa.
  Money operator -() => Money(-pesos);

  /// Multiplica por un factor (p. ej. una cuota × número de cuotas) y redondea
  /// al peso más cercano, manteniendo la regla de "todo en enteros".
  Money operator *(num factor) => Money((pesos * factor).round());

  bool get isNegative => pesos < 0;
  bool get isPositive => pesos > 0;
  bool get isZero => pesos == 0;

  /// Valor absoluto (útil para mostrar el tamaño de un gasto sin el signo).
  Money get abs => Money(pesos.abs());

  // --- Formato para mostrar en pantalla ---

  static final NumberFormat _formatoCop = NumberFormat.currency(
    locale: 'es_CO',
    symbol: r'$',
    decimalDigits: 0,
    // ¤ es el marcador del símbolo de moneda. Lo ponemos ADELANTE, como en
    // Colombia: "$500.000" (no "500.000 $").
    customPattern: '¤#,##0',
  );

  /// Formato colombiano completo: `$1.200.000` (punto como separador de miles,
  /// sin decimales).
  String format() => _formatoCop.format(pesos);

  @override
  int compareTo(Money other) => pesos.compareTo(other.pesos);

  bool operator <(Money other) => pesos < other.pesos;
  bool operator <=(Money other) => pesos <= other.pesos;
  bool operator >(Money other) => pesos > other.pesos;
  bool operator >=(Money other) => pesos >= other.pesos;

  @override
  bool operator ==(Object other) => other is Money && other.pesos == pesos;

  @override
  int get hashCode => pesos.hashCode;

  @override
  String toString() => 'Money(${format()})';
}
