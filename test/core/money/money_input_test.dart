import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/money/money_input.dart';

TextEditingValue _apply(String text, {int? cursor, String old = ''}) {
  final f = ThousandsSeparatorInputFormatter();
  final nv = TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: cursor ?? text.length),
  );
  final ov = TextEditingValue(
    text: old,
    selection: TextSelection.collapsed(offset: old.length),
  );
  return f.formatEditUpdate(ov, nv);
}

void main() {
  group('ThousandsSeparatorInputFormatter', () {
    test('agrupa miles en vivo', () {
      expect(_apply('1200000').text, '1.200.000');
    });

    test('pegar un monto con decimales descarta la parte decimal (no ~100x)',
        () {
      // Antes '1.234,56' daba '123.456' (≈100x). Ahora trunca el decimal.
      expect(_apply('1.234,56').text, '1.234');
      expect(_apply('1234,5').text, '1.234');
      expect(_apply('1234.50').text, '1.234'); // punto decimal de 1-2 al final
    });

    test('preserva grupos de miles bien formados al pegar', () {
      expect(_apply('1.200.000').text, '1.200.000');
    });

    test('preserva el cursor al editar en medio (no salta al final)', () {
      // Entrada '1000000' con el cursor tras el primer dígito → en '1.000.000'
      // el cursor debe quedar tras ese mismo dígito (offset 1), no al final.
      final r = _apply('1000000', cursor: 1);
      expect(r.text, '1.000.000');
      expect(r.selection.baseOffset, 1);
    });

    test('rechaza desborde de int64 dejando el valor anterior', () {
      final r = _apply('99999999999999999999', old: '1.000');
      expect(r.text, '1.000');
    });
  });
}
