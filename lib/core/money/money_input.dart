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

  static final RegExp _nonDigit = RegExp(r'[^0-9]');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final raw = newValue.text;
    if (raw.isEmpty) return newValue;

    final negative =
        allowNegative && (raw.startsWith('-') || raw.startsWith('−'));
    final isDeletion = raw.length < oldValue.text.length;

    // Descarta una parte decimal pegada (Excel/banco): la coma decimal de es_CO,
    // o un punto con 1-2 dígitos al final (los miles van en grupos de 3). El COP
    // es entero, así que '1.234,56' → '1.234' en vez de fundirse en '123.456'
    // (≈100x). SOLO al escribir/pegar: al BORRAR esta heurística confundía el
    // grupo de miles recién truncado con decimales ('1.053.492' − backspace →
    // '1.053.49' → cortaba '.49' y desaparecían 3 dígitos de un golpe —
    // hallazgo del 1er tester: "borra por lote").
    var body = raw;
    if (!isDeletion) {
      final coma = body.lastIndexOf(',');
      if (coma != -1) body = body.substring(0, coma);
      final dec = RegExp(r'\.\d{1,2}$').firstMatch(body);
      if (dec != null) body = body.substring(0, dec.start);
    }

    var digits = body.replaceAll(_nonDigit, '');

    // Posición del cursor medida en DÍGITOS a su izquierda (los separadores no
    // cuentan), para reubicarlo tras reformatear.
    final selBase = newValue.selection.baseOffset;
    final cursor = selBase < 0 ? raw.length : selBase.clamp(0, raw.length);
    var digitsLeft = raw.substring(0, cursor).replaceAll(_nonDigit, '').length;

    // Borrar un SEPARADOR era una tecla muerta: el punto se regeneraba al
    // reformatear y el monto no cambiaba. Si la eliminación no quitó ningún
    // dígito, se quita también el dígito vecino (el anterior con backspace,
    // el siguiente con suprimir), como se espera de un campo de dinero.
    if (isDeletion && digits.isNotEmpty) {
      final oldDigits = oldValue.text.replaceAll(_nonDigit, '').length;
      final oldCursor = oldValue.selection.baseOffset;
      if (digits.length == oldDigits) {
        if (oldCursor >= 0 && cursor >= oldCursor) {
          // Suprimir (hacia adelante): borra el dígito siguiente.
          if (digitsLeft < digits.length) {
            digits =
                digits.substring(0, digitsLeft) +
                digits.substring(digitsLeft + 1);
          }
        } else if (digitsLeft > 0) {
          // Backspace: borra el dígito anterior al cursor.
          digits =
              digits.substring(0, digitsLeft - 1) +
              digits.substring(digitsLeft);
          digitsLeft--;
        }
      }
    }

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

    // Reubica el cursor tras la misma cantidad de dígitos en el texto
    // formateado, en vez de saltar siempre al final (lo que impedía corregir
    // un dígito en medio de un monto largo).
    var offset = 0;
    var seen = 0;
    while (offset < formatted.length && seen < digitsLeft) {
      if (_isDigit(formatted.codeUnitAt(offset))) seen++;
      offset++;
    }

    return TextEditingValue(
      text: formatted,
      selection: TextSelection.collapsed(offset: offset),
    );
  }

  static bool _isDigit(int codeUnit) => codeUnit >= 0x30 && codeUnit <= 0x39;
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
