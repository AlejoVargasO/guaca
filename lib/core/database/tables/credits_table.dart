import 'package:drift/drift.dart';

/// Tipo de crédito formal. Guardado como texto (`textEnum`): si más adelante
/// agregamos un tipo (p. ej. libranza), el orden de los demás no se corre.
enum CreditType { creditCard, loan }

/// Cómo se calcula el pago mínimo de una tarjeta (solo aplica a creditCard):
/// un valor fijo en pesos, o un porcentaje del saldo.
enum MinPaymentType { fixedAmount, percentOfBalance }

/// Modalidad regulatoria del crédito, que determina **qué techo de usura** le
/// aplica (la SFC certifica techos distintos): consumo/ordinario vs. crédito de
/// bajo monto. Sin esto, un crédito de bajo monto legal (p. ej. 35% E.A.) se
/// marcaba como usurero al compararlo siempre contra el techo de consumo.
enum CreditModality { consumo, bajoMonto }

/// Créditos **formales**: tarjeta de crédito y préstamos de sistema francés.
///
/// Una sola tabla con discriminador `type` porque el motor de deudas (DTI,
/// "libre de deudas el [fecha]", estrategias) trata cualquier crédito formal con
/// el mismo par mínimo: **saldo + tasaEa**. Lo específico de cada tipo va
/// nullable y se valida en dominio (Drift no hace CHECK por tipo limpio):
///   creditCard ⇒ creditLimit, cutDay, paymentDueDay, minPaymentType/Value.
///   loan       ⇒ termMonths, startDate, paymentDueDay (la cuota francesa se
///                CALCULA desde principalOriginal/tasaEa/termMonths; no se guarda
///                para no tener un dato que pueda contradecir el cálculo).
class Credits extends Table {
  IntColumn get id => integer().autoIncrement()();

  TextColumn get type => textEnum<CreditType>()();

  /// Nombre que le da el usuario: "Visa Bancolombia", "Crédito de carro".
  TextColumn get name => text().withLength(min: 1, max: 60)();

  /// Código de institución del catálogo. Nullable: entidad no listada.
  TextColumn get institutionCode => text().nullable()();

  /// Saldo ACTUAL adeudado hoy, en pesos enteros (Money). Baja con cada pago.
  IntColumn get currentBalance => integer()();

  /// Monto ORIGINAL prestado, en pesos enteros. Base de la cuota francesa en un
  /// préstamo; informativo en tarjeta. Nullable.
  IntColumn get principalOriginal => integer().nullable()();

  /// Tasa efectiva ANUAL como fracción (0.2879 = 28,79% E.A.). Misma convención
  /// que FinancialParameters. De aquí se deriva i_mensual COMPUESTO, nunca EA/12.
  RealColumn get tasaEa => real()();

  // --- Solo tarjeta de crédito (nullable para préstamos) ---

  /// Cupo total aprobado, en pesos. El disponible se deriva: limit − balance.
  IntColumn get creditLimit => integer().nullable()();

  /// Día del mes de corte (facturación), 1–31.
  IntColumn get cutDay => integer().nullable()();

  /// Día límite de pago, 1–31. También lo usa el préstamo.
  IntColumn get paymentDueDay => integer().nullable()();

  /// Cuota de manejo mensual fija, en pesos (Nu/RappiCard = $0/null). La app la
  /// cobra sola cada mes como un gasto en la tarjeta (sube la deuda) y la suma al
  /// DTI. Nullable: la mayoría de captura sin ella.
  IntColumn get cuotaManejo => integer().nullable()();

  /// Próximo mes en que toca cobrar la cuota de manejo (día de cargo = `cutDay`
  /// o el 1). Idempotencia del cobro automático: el barrido cobra todo lo
  /// pendiente hasta hoy y avanza esta fecha. Nullable: sin cuota o sin agendar.
  DateTimeColumn get cuotaManejoNextCharge => dateTime().nullable()();

  TextColumn get minPaymentType => textEnum<MinPaymentType>().nullable()();

  /// Valor del pago mínimo: pesos si fixedAmount; fracción (0.05) si
  /// percentOfBalance. REAL para admitir ambos.
  RealColumn get minPaymentValue => real().nullable()();

  /// Piso en pesos del pago mínimo cuando es por % del saldo (en Colombia el
  /// mínimo siempre tiene un piso, p. ej. "$X o el 4%, lo mayor"). Nullable: si
  /// no se captura, el % manda solo.
  IntColumn get minPaymentFloor => integer().nullable()();

  /// Modalidad regulatoria (para elegir el techo de usura correcto). Nullable:
  /// los créditos antiguos y los que no se especifican se tratan como consumo.
  TextColumn get modality => textEnum<CreditModality>().nullable()();

  // --- Solo préstamo francés (nullable para tarjetas) ---

  /// Plazo en meses. Con tasaEa + principalOriginal define la cuota.
  IntColumn get termMonths => integer().nullable()();

  /// Fecha de desembolso / primera cuota.
  DateTimeColumn get startDate => dateTime().nullable()();

  // --- Estado / metadatos ---

  /// Saldada y archivada (no se borra: historial de intereses pagados).
  BoolColumn get isPaid => boolean().withDefault(const Constant(false))();
  DateTimeColumn get settledAt => dateTime().nullable()();

  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}
