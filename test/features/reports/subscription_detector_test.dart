import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/categories_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/reports/domain/subscription_detector.dart';
import 'package:guaca/features/transactions/data/transaction_view.dart';

void main() {
  final now = DateTime(2026, 7, 2);
  var nextId = 1;

  Category cat(CategoryBucket? bucket) => Category(
        id: 99,
        name: 'X',
        kind: CategoryKind.expense,
        icon: 'x',
        color: 0,
        bucket: bucket,
        isDefault: false,
        archived: false,
        sortOrder: 0,
      );

  TransactionView movement({
    String? recipient,
    String? note,
    required int amount,
    required DateTime date,
    TransactionType type = TransactionType.expense,
    int? linkedTo,
    int? planId,
    CategoryBucket? bucket,
  }) {
    return TransactionView(
      transaction: Transaction(
        id: nextId++,
        type: type,
        amount: amount,
        date: date,
        recipientName: recipient,
        note: note,
        linkedTransactionId: linkedTo,
        installmentPurchaseId: planId,
        createdAt: date,
        updatedAt: date,
      ),
      category: bucket == null ? null : cat(bucket),
      account: null,
    );
  }

  setUp(() => nextId = 1);

  test('tres meses seguidos con el mismo nombre y monto: sospechoso', () {
    final views = [
      movement(recipient: 'Netflix', amount: 30000, date: DateTime(2026, 4, 5)),
      movement(recipient: 'Netflix', amount: 30000, date: DateTime(2026, 5, 5)),
      movement(recipient: 'Netflix', amount: 30000, date: DateTime(2026, 6, 5)),
    ];
    final result = detectSubscriptions(views, now: now);
    expect(result.length, 1);
    final s = result.single;
    expect(s.key, 'netflix');
    expect(s.name, 'Netflix');
    expect(s.typicalAmount, 30000);
    expect(s.monthsSeen, 3);
    expect(s.lastSeen, DateTime(2026, 6, 5));
  });

  test('la normalización agrupa mayúsculas/espacios y el monto tolera ±15%',
      () {
    final views = [
      movement(recipient: 'Spotify ', amount: 16900, date: DateTime(2026, 4, 1)),
      movement(recipient: 'spotify', amount: 17500, date: DateTime(2026, 5, 1)),
      movement(recipient: 'SPOTIFY', amount: 16500, date: DateTime(2026, 6, 1)),
      // Un cargo atípico (compra puntual con el mismo nombre): fuera del ±15%,
      // no rompe el grupo ni infla el monto típico.
      movement(recipient: 'Spotify', amount: 90000, date: DateTime(2026, 6, 15)),
    ];
    final result = detectSubscriptions(views, now: now);
    expect(result.length, 1);
    expect(result.single.key, 'spotify');
    expect(result.single.typicalAmount, 16900);
  });

  test('dos meses no bastan; tres cobros en el MISMO mes tampoco', () {
    final views = [
      movement(recipient: 'Gym', amount: 80000, date: DateTime(2026, 5, 1)),
      movement(recipient: 'Gym', amount: 80000, date: DateTime(2026, 6, 1)),
      movement(recipient: 'Apps', amount: 10000, date: DateTime(2026, 6, 1)),
      movement(recipient: 'Apps', amount: 10000, date: DateTime(2026, 6, 10)),
      movement(recipient: 'Apps', amount: 10000, date: DateTime(2026, 6, 20)),
    ];
    expect(detectSubscriptions(views, now: now), isEmpty);
  });

  test('un hueco de más de un mes rompe la cadencia', () {
    final views = [
      movement(recipient: 'Curso', amount: 50000, date: DateTime(2026, 1, 1)),
      movement(recipient: 'Curso', amount: 50000, date: DateTime(2026, 2, 1)),
      movement(recipient: 'Curso', amount: 50000, date: DateTime(2026, 6, 1)),
    ];
    expect(detectSubscriptions(views, now: now), isEmpty);
  });

  test('saltarse UN mes se tolera (cobro que cae en el mes siguiente)', () {
    final views = [
      movement(recipient: 'iCloud', amount: 12900, date: DateTime(2026, 2, 28)),
      movement(recipient: 'iCloud', amount: 12900, date: DateTime(2026, 4, 2)),
      movement(recipient: 'iCloud', amount: 12900, date: DateTime(2026, 6, 1)),
    ];
    final result = detectSubscriptions(views, now: now);
    expect(result.length, 1);
    expect(result.single.monthsSeen, 3);
  });

  test('una suscripción que dejó de cobrarse hace más de 2 meses no es accionable',
      () {
    final views = [
      movement(recipient: 'Revista', amount: 20000, date: DateTime(2026, 1, 1)),
      movement(recipient: 'Revista', amount: 20000, date: DateTime(2026, 2, 1)),
      movement(recipient: 'Revista', amount: 20000, date: DateTime(2026, 3, 1)),
    ];
    expect(detectSubscriptions(views, now: now), isEmpty);
  });

  test('los movimientos del motor de recurrencias agrupan por el nombre de la regla',
      () {
    final views = [
      movement(note: 'Recurrente: Disney+', amount: 25000, date: DateTime(2026, 4, 10)),
      movement(note: 'Recurrente: Disney+', amount: 25000, date: DateTime(2026, 5, 10)),
      movement(note: 'Recurrente: Disney+', amount: 25000, date: DateTime(2026, 6, 10)),
    ];
    final result = detectSubscriptions(views, now: now);
    expect(result.length, 1);
    expect(result.single.key, 'disney+');
    expect(result.single.name, 'Disney+');
  });

  test('excluye costos ligados, cuotas de planes, cargos del sistema e ingresos',
      () {
    final views = [
      // 4×1000 tres meses (costo ligado): no es una suscripción.
      movement(note: '4×1000', amount: 2000, date: DateTime(2026, 4, 1), linkedTo: 99),
      movement(note: '4×1000', amount: 2000, date: DateTime(2026, 5, 1), linkedTo: 99),
      movement(note: '4×1000', amount: 2000, date: DateTime(2026, 6, 1), linkedTo: 99),
      // Cuota de manejo automática: se gestiona en la tarjeta.
      movement(note: 'Cuota de manejo', amount: 35000, date: DateTime(2026, 4, 15)),
      movement(note: 'Cuota de manejo', amount: 35000, date: DateTime(2026, 5, 15)),
      movement(note: 'Cuota de manejo', amount: 35000, date: DateTime(2026, 6, 15)),
      // Cuota de una compra a cuotas: ya es un plan visible.
      movement(note: 'Nevera', amount: 100000, date: DateTime(2026, 4, 1), planId: 7),
      movement(note: 'Nevera', amount: 100000, date: DateTime(2026, 5, 1), planId: 7),
      movement(note: 'Nevera', amount: 100000, date: DateTime(2026, 6, 1), planId: 7),
      // Un ingreso recurrente (nómina) no es una suscripción.
      movement(recipient: 'Empresa', amount: 2500000, date: DateTime(2026, 4, 30), type: TransactionType.income),
      movement(recipient: 'Empresa', amount: 2500000, date: DateTime(2026, 5, 30), type: TransactionType.income),
      movement(recipient: 'Empresa', amount: 2500000, date: DateTime(2026, 6, 30), type: TransactionType.income),
      // Sin nombre ni nota: no hay con qué agrupar.
      movement(amount: 15000, date: DateTime(2026, 4, 1)),
      movement(amount: 15000, date: DateTime(2026, 5, 1)),
      movement(amount: 15000, date: DateTime(2026, 6, 1)),
    ];
    expect(detectSubscriptions(views, now: now), isEmpty);
  });

  test('un pago SEMANAL estable no es una suscripción mensual (cadencia)', () {
    // 4 cobros/mes × 3 meses: "~$80.000/mes" mentiría 4× (HIGH del review).
    final views = [
      for (var m = 4; m <= 6; m++)
        for (final day in [1, 8, 15, 22])
          movement(
              recipient: 'Doña Marta',
              amount: 80000,
              date: DateTime(2026, m, day)),
    ];
    expect(detectSubscriptions(views, now: now), isEmpty);
  });

  test('un pago QUINCENAL estable tampoco (2 cobros/mes)', () {
    final views = [
      for (var m = 4; m <= 6; m++)
        for (final day in [1, 15])
          movement(
              recipient: 'Gimnasio',
              amount: 45000,
              date: DateTime(2026, m, day)),
    ];
    expect(detectSubscriptions(views, now: now), isEmpty);
  });

  test('UN mes con cobro doble (ciclo que cruza el corte) se tolera', () {
    final views = [
      movement(recipient: 'HBO', amount: 20000, date: DateTime(2026, 4, 30)),
      movement(recipient: 'HBO', amount: 20000, date: DateTime(2026, 5, 1)),
      movement(recipient: 'HBO', amount: 20000, date: DateTime(2026, 5, 31)),
      movement(recipient: 'HBO', amount: 20000, date: DateTime(2026, 6, 30)),
    ];
    final result = detectSubscriptions(views, now: now);
    expect(result.length, 1);
    expect(result.single.key, 'hbo');
  });

  test('una categoría de NECESIDAD no es sugerible (arriendo, pensión)', () {
    // El arriendo mensual estable calificaría perfecto, pero "¿todavía la
    // usas?" no aplica a una necesidad (review).
    final views = [
      for (var m = 4; m <= 6; m++)
        movement(
            recipient: 'Arriendo Sra. Gloria',
            amount: 1500000,
            date: DateTime(2026, m, 1),
            bucket: CategoryBucket.need),
    ];
    expect(detectSubscriptions(views, now: now), isEmpty);
  });

  test('la misma serie con categoría de GUSTO sí es sugerible', () {
    final views = [
      for (var m = 4; m <= 6; m++)
        movement(
            recipient: 'Gym',
            amount: 90000,
            date: DateTime(2026, m, 1),
            bucket: CategoryBucket.want),
    ];
    expect(detectSubscriptions(views, now: now).length, 1);
  });

  test('los acentos se pliegan: "Nétflix" y "netflix" agrupan y la clave es estable',
      () {
    final views = [
      movement(recipient: 'Nétflix', amount: 30000, date: DateTime(2026, 4, 5)),
      movement(recipient: 'netflix', amount: 30000, date: DateTime(2026, 5, 5)),
      movement(recipient: 'NETFLIX', amount: 30000, date: DateTime(2026, 6, 5)),
    ];
    final result = detectSubscriptions(views, now: now);
    expect(result.length, 1);
    expect(result.single.key, 'netflix');
  });

  test('ordena por monto típico descendente', () {
    final views = [
      for (var m = 4; m <= 6; m++) ...[
        movement(recipient: 'Netflix', amount: 30000, date: DateTime(2026, m, 5)),
        movement(recipient: 'Spotify', amount: 16900, date: DateTime(2026, m, 7)),
        movement(recipient: 'Gym', amount: 90000, date: DateTime(2026, m, 1)),
      ],
    ];
    final result = detectSubscriptions(views, now: now);
    expect([for (final s in result) s.key], ['gym', 'netflix', 'spotify']);
  });
}
