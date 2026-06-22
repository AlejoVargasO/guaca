import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';

/// El ingreso "híbrido": el manual (si se fijó) gana al derivado; si no hay
/// manual, se usa el derivado; si no hay ninguno, queda desconocido.
void main() {
  test('manual fijado gana al derivado', () {
    final info = resolveIncome(manual: 2500000, derived: 1000000);
    expect(info.amount, 2500000);
    expect(info.isManual, isTrue);
  });

  test('manual en 0 o negativo no cuenta: usa el derivado', () {
    expect(resolveIncome(manual: 0, derived: 1000000).amount, 1000000);
    expect(resolveIncome(manual: 0, derived: 1000000).isManual, isFalse);
  });

  test('sin manual usa el derivado', () {
    final info = resolveIncome(manual: null, derived: 1000000);
    expect(info.amount, 1000000);
    expect(info.isManual, isFalse);
  });

  test('sin nada, ingreso desconocido', () {
    final info = resolveIncome(manual: null, derived: null);
    expect(info.amount, isNull);
    expect(info.isManual, isFalse);
  });
}
