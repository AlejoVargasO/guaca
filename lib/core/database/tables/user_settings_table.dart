import 'package:drift/drift.dart';

/// Ajustes del usuario, **locales a este dispositivo**: un simple par clave-valor.
///
/// Nace para el "ingreso mensual" que el usuario fija a mano (DTI híbrido: por
/// defecto se deriva de los movimientos, pero se puede sobrescribir). Es genérica
/// a propósito —cabrán aquí preferencias futuras (tema, recordatorios)— y queda
/// **fuera** de [FinancialParameters], que es para parámetros del país (usura,
/// UVT) que la Fase 7 empujará desde el servidor.
///
/// El valor se guarda como texto y cada lectura lo interpreta (entero, bool…),
/// para no atarse a un tipo por columna.
class UserSettings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column> get primaryKey => {key};
}
