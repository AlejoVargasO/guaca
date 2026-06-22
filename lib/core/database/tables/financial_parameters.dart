import 'package:drift/drift.dart';

/// Parámetros financieros que **cambian con el tiempo** y NO deben ir
/// hardcodeados: tasa de usura por modalidad, IBC, UVT, inflación de referencia.
///
/// Guardamos un histórico con **fecha de vigencia** para poder consultar el
/// valor correcto en cualquier fecha (la usura cambia cada mes; la UVT, cada año).
/// Para obtener el valor vigente se busca la fila con la `effectiveFrom` más
/// reciente que sea menor o igual a la fecha consultada.
class FinancialParameters extends Table {
  /// Clave del parámetro. Convención con puntos para incluir la modalidad,
  /// p. ej. 'usura.consumo', 'usura.bajo_monto', 'ibc.consumo', 'uvt', 'inflacion'.
  TextColumn get key => text()();

  /// Fecha desde la que rige este valor.
  DateTimeColumn get effectiveFrom => dateTime()();

  /// Valor del parámetro:
  /// - Tasas: fracción decimal anual efectiva (E.A.), p. ej. 0.2879 = 28.79% E.A.
  /// - Montos (UVT): el valor en pesos, p. ej. 52374.
  RealColumn get value => real()();

  /// Etiqueta legible opcional, para mostrar en pantalla.
  TextColumn get label => text().nullable()();

  /// La clave + la fecha de vigencia identifican cada fila (permite histórico).
  @override
  Set<Column> get primaryKey => {key, effectiveFrom};
}
