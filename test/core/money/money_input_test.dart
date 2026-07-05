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

    test(
      'pegar un monto con decimales descarta la parte decimal (no ~100x)',
      () {
        // Antes '1.234,56' daba '123.456' (≈100x). Ahora trunca el decimal.
        expect(_apply('1.234,56').text, '1.234');
        expect(_apply('1234,5').text, '1.234');
        expect(
          _apply('1234.50').text,
          '1.234',
        ); // punto decimal de 1-2 al final
      },
    );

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

    test('borrar el último dígito borra UNO, no el grupo completo', () {
      // Hallazgo del 1er tester: '1.053.492' − backspace dejaba '1.053' (la
      // heurística de decimales pegados se comía '.49'). Debe dar '105.349'.
      final r = _apply('1.053.49', old: '1.053.492');
      expect(r.text, '105.349');
    });

    test('backspace sobre un separador borra el dígito anterior (no es tecla '
        'muerta)', () {
      // '1.053.|492' − backspace elimina el punto → '1.053492' con cursor 5.
      // Antes el punto se regeneraba y el monto no cambiaba; ahora cae el '3'.
      final r = _apply('1.053492', cursor: 5, old: '1.053.492');
      expect(r.text, '105.492');
      expect(r.selection.baseOffset, 3); // tras '105'
    });

    test('borrar una selección de varios dígitos sigue funcionando', () {
      // Usuario selecciona '.053.' y borra: quedan '1492' → '1.492'.
      final r = _apply('1492', cursor: 1, old: '1.053.492');
      expect(r.text, '1.492');
      expect(r.selection.baseOffset, 1);
    });

    test('borrar hasta vaciar el campo lo deja vacío', () {
      final r = _apply('', old: '5');
      expect(r.text, '');
    });
  });
}
