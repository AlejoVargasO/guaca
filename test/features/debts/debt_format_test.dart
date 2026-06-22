import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/features/debts/presentation/debt_format.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('es', null));

  group('formatMonths', () {
    test('meses sueltos', () {
      expect(formatMonths(0), 'ya');
      expect(formatMonths(1), '1 mes');
      expect(formatMonths(8), '8 meses');
    });
    test('años exactos y mixtos', () {
      expect(formatMonths(12), '1 año');
      expect(formatMonths(24), '2 años');
      expect(formatMonths(14), '1 año y 2 meses');
      expect(formatMonths(13), '1 año y 1 mes');
    });
  });

  group('freeDateLabel', () {
    test('suma meses a la fecha base, en español', () {
      final base = DateTime(2026, 6, 15);
      expect(freeDateLabel(0, now: base), 'junio de 2026');
      expect(freeDateLabel(8, now: base), 'febrero de 2027');
      expect(freeDateLabel(12, now: base), 'junio de 2027');
    });
  });
}
