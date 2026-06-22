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
  ///
  /// Precondición: el resultado debe caber en el rango de enteros exactos
  /// (|pesos·factor| < 2^53 cuando `factor` es `double`). Los montos de finanzas
  /// personales están muy por debajo; fuera de ese rango el `double` intermedio
  /// pierde precisión. El `factor` debe ser **finito**: uno Infinity/NaN haría
  /// que `.round()` lance, señal de una tasa sin acotar (ver el tope de tasa).
  Money operator *(num factor) {
    assert(factor is! double || factor.isFinite,
        'factor no finito en Money.*: tasa sin acotar');
    return Money((pesos * factor).round());
  }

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
  ///
  /// Los negativos usan el guion tipográfico **U+2212 ("−")** y el símbolo va
  /// pegado: `−$1.000`. Así el glifo es consistente en TODA la app (las tarjetas
  /// de cuenta, el flujo del mes, etc.), en vez del guion ASCII que mete `intl`.
  String format() {
    if (pesos < 0) return '−${_formatoCop.format(-pesos)}';
    return _formatoCop.format(pesos);
  }

  /// Interpreta lo que el usuario teclea en un campo de dinero y lo convierte a
  /// `Money`, o devuelve `null` si la entrada no es válida.
  ///
  /// Reglas (defensa central para que cada formulario no reinvente su regex):
  /// - Acepta dígitos planos (`1200000`) o con separador de miles **bien
  ///   formado** (puntos en grupos de 3: `1.200.000`), más el símbolo `$` y los
  ///   espacios EXTERNOS.
  /// - Acepta un único signo negativo al inicio **solo** si [allowNegative].
  /// - Rechaza entradas malformadas como `1-2`, `5-`, `--5` o `abc`
  ///   (devuelve `null` en vez de coaccionar a 0 en silencio).
  /// - El COP es un entero de pesos: **no hay decimales**. Cualquier separador
  ///   decimal (coma, o un punto que no agrupe de a 3) o espacio/salto INTERNO
  ///   devuelve `null` en vez de fundirse en silencio (`1.5`→15, `1\n000`→1000).
  /// - Rechaza montos que **desbordan** el entero de 64 bits (devuelve `null`,
  ///   para poder avisar "monto demasiado grande" en vez de guardar 0).
  static Money? tryParse(String text, {bool allowNegative = false}) {
    var s = text.trim();
    if (s.isEmpty) return null;
    // Normaliza el guion U+2212 a ASCII y quita el símbolo de moneda y los
    // espacios EXTERNOS (no los internos: un pegado multilínea no debe fundirse).
    s = s.replaceAll('−', '-').replaceAll(r'$', '').trim();
    final plano = RegExp(r'^-?\d+$').hasMatch(s);
    final miles = RegExp(r'^-?\d{1,3}(\.\d{3})+$').hasMatch(s);
    if (!plano && !miles) return null;
    if (s.startsWith('-') && !allowNegative) return null;
    final value = int.tryParse(s.replaceAll('.', '')); // null si desborda int64
    if (value == null) return null;
    return Money(value);
  }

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
