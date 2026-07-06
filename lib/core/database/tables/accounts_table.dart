import 'package:drift/drift.dart';

/// Tipo de cuenta donde el usuario tiene (o debe) su plata.
enum AccountType {
  efectivo,
  cuentaBancaria,
  billetera,
  tarjetaCredito,
  ahorro,

  /// CDT o inversión a término (Rappi CDT, CDT bancario): plata NO líquida
  /// que rinde. Suma al patrimonio como cualquier cuenta, pero al ser tipo
  /// propio no cuenta como "cuenta de ahorro" para el fondo de emergencia
  /// (un CDT no se puede tocar en una urgencia sin castigo).
  cdt,
  otro,
}

/// Cuentas y billeteras del usuario: el "dónde está mi dinero".
///
/// El saldo se guarda en **pesos colombianos enteros** (ver `Money`). En la
/// Fase 2, cada transacción ajustará este saldo de forma atómica.
class Accounts extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Nombre que le pone el usuario (p. ej. "Bancolombia ahorros", "Efectivo").
  TextColumn get name => text().withLength(min: 1, max: 60)();

  /// Tipo de cuenta, guardado como el nombre del enum.
  TextColumn get type => textEnum<AccountType>()();

  /// Código de la institución del catálogo (p. ej. 'bancolombia', 'nequi').
  /// Nulo para efectivo u "otro".
  TextColumn get institutionCode => text().nullable()();

  /// Saldo actual en pesos colombianos enteros.
  IntColumn get balance => integer().withDefault(const Constant(0))();

  /// Cuenta archivada: se oculta sin borrar su historial.
  BoolColumn get archived => boolean().withDefault(const Constant(false))();

  /// Cuenta de ahorro **marcada** para la exención del 4×1000 (350 UVT/mes). Los
  /// débitos desde ella no pagan 4×1000 hasta ese tope mensual acumulado. Solo
  /// tiene sentido en cuentas de ahorro. Default false.
  BoolColumn get gmfExempt => boolean().withDefault(const Constant(false))();

  /// Rentabilidad anual de la cuenta (fracción E.A.: 0.13 = 13%) para las que
  /// rinden (Nu, bolsillos, CDTs). INFORMATIVA: la app PROYECTA el rendimiento
  /// mensual pero jamás acredita plata sola — el rendimiento real lo consigna
  /// el banco (ya con retención descontada) y el usuario lo anota como ingreso
  /// (o con un pago fijo de ingreso). Nullable = la cuenta no rinde. (v19)
  RealColumn get interestRateEa => real().nullable()();

  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}
