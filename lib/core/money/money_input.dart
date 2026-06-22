import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:guaca/core/money/money.dart';

/// Formateador que agrupa los miles **mientras el usuario teclea**: convierte
/// `1200000` en `1.200.000` en vivo. Reutilizado por todos los campos de dinero
/// (cuentas, movimientos, créditos, deudas informales, presupuestos) para que la
/// regla de "cómo se ve un monto que se escribe" viva en un solo sitio.
///
/// También **rechaza** entradas que desbordarían el entero de 64 bits (deja el
/// valor anterior), evitando el viejo bug de "monto enorme → se guarda $0".
class ThousandsSeparatorInputFormatter extends TextInputFormatter {
  /// Permite un signo `-` inicial (p. ej. el saldo de una cuenta puede ser
  /// negativo). Los montos que siempre son positivos lo dejan en `false`.
  final bool allowNegative;

  ThousandsSeparatorInputFormatter({this.allowNegative = false});

  static final NumberFormat _grouping = NumberFormat.decimalPattern('es_CO');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final raw = newValue.text;
    if (raw.isEmpty) return newValue;

    final negative = allowNegative && (raw.startsWith('-') || raw.startsWith('−'));
    final digits = raw.replaceAll(RegExp(r'[^0-9]'), '');

    if (digits.isEmpty) {
      // Solo el signo, todavía sin dígitos.
      final text = negative ? '-' : '';
      return TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }

    final value = int.tryParse(digits);
    if (value == null) return oldValue; // desborda int64 → rechaza el cambio

    final formatted = (negative ? '-' : '') + _grouping.format(value);
    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: formatted.length),
    );
  }
}

/// Formatea un entero de pesos con separadores de miles (sin símbolo `$`), para
/// **precargar** un campo de dinero en modo edición: `1200000` → `1.200.000`.
String groupThousands(int value) {
  final negative = value < 0;
  final text = NumberFormat.decimalPattern('es_CO').format(value.abs());
  return negative ? '-$text' : text;
}

/// Atajo: el valor entero de pesos de un campo, o 0 si está vacío/ inválido.
/// Para usar tras validar (cuando ya sabes que el texto es válido).
int moneyOrZero(String text) => Money.tryParse(text)?.pesos ?? 0;

/// Validador central para campos de dinero, usado en los `validator:` de los
/// formularios. Devuelve `null` si es válido, o un mensaje de error claro.
///
/// Distingue tres casos (antes todos caían en "Escribe un monto"):
/// - vacío/sin dígitos → "Escribe un monto"
/// - desborde → "El monto es demasiado grande"
/// - <= 0 cuando se exige positivo → "Debe ser mayor que cero"
String? validateMoney(
  String? text, {
  bool allowNegative = false,
  bool requirePositive = true,
  String emptyMessage = 'Escribe un monto',
}) {
  final s = (text ?? '').trim();
  if (s.replaceAll(RegExp(r'[^0-9]'), '').isEmpty) return emptyMessage;
  final money = Money.tryParse(s, allowNegative: allowNegative);
  if (money == null) return 'El monto es demasiado grande';
  if (requirePositive && money.pesos <= 0) return 'Debe ser mayor que cero';
  return null;
}
