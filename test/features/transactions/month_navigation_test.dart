import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/features/transactions/presentation/transaction_providers.dart';

void main() {
  test('next() no avanza más allá del mes en curso', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    final notifier = container.read(selectedMonthProvider.notifier);
    final now = DateTime.now();
    final currentMonth = DateTime(now.year, now.month);

    // Empieza en el mes en curso; intentar avanzar no debe cambiar nada.
    expect(container.read(selectedMonthProvider), currentMonth);
    notifier.next();
    expect(container.read(selectedMonthProvider), currentMonth);

    // Tras retroceder, sí puede volver a avanzar hasta el mes en curso.
    notifier.previous();
    expect(container.read(selectedMonthProvider).isBefore(currentMonth), isTrue);
    notifier.next();
    expect(container.read(selectedMonthProvider), currentMonth);
  });

  test('isBeforeCurrentMonth distingue pasado de presente', () {
    final now = DateTime.now();
    final currentMonth = DateTime(now.year, now.month);
    final lastMonth = DateTime(now.year, now.month - 1);
    expect(isBeforeCurrentMonth(currentMonth), isFalse);
    expect(isBeforeCurrentMonth(lastMonth), isTrue);
  });
}
