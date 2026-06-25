import 'package:drift/drift.dart';

/// Tipo de cuenta donde el usuario tiene (o debe) su plata.
enum AccountType {
  efectivo,
  cuentaBancaria,
  billetera,
  tarjetaCredito,
  ahorro,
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

  DateTimeColumn get createdAt => dateTime().withDefault(currentDateAndTime)();
  DateTimeColumn get updatedAt => dateTime().withDefault(currentDateAndTime)();
}
