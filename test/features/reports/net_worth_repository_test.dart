import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/features/reports/data/net_worth_repository.dart';

void main() {
  late AppDatabase db;
  late NetWorthRepository repo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = NetWorthRepository(db);
  });

  tearDown(() => db.close());

  Future<List<NetWorthSnapshot>> all() => db.select(db.netWorthSnapshots).get();

  test('recordSnapshot normaliza al mes (clave estable, independiente de TZ)',
      () async {
    await repo.recordSnapshot(DateTime(2026, 6, 17), 1000000);
    final snap = (await all()).single;
    // La clave es el mediodía UTC del día 1: leído de vuelta, el MES es junio
    // sin importar la zona del runner (no se compara la hora exacta).
    expect(snap.month.year, 2026);
    expect(snap.month.month, 6);
    expect(snap.netWorth, 1000000);
  });

  test('upsert idempotente: dos grabaciones del mismo mes = una fila, valor nuevo',
      () async {
    await repo.recordSnapshot(DateTime(2026, 6, 5), 1000000);
    await repo.recordSnapshot(DateTime(2026, 6, 20), 1250000); // mismo mes
    final snaps = await all();
    expect(snaps.length, 1); // no duplica
    expect(snaps.single.netWorth, 1250000); // se actualizó
  });

  test('meses distintos = filas distintas', () async {
    await repo.recordSnapshot(DateTime(2026, 5, 1), 800000);
    await repo.recordSnapshot(DateTime(2026, 6, 1), 1000000);
    expect((await all()).length, 2);
  });

  test('admite patrimonio negativo (deudas > activos)', () async {
    await repo.recordSnapshot(DateTime(2026, 6, 1), -500000);
    expect((await all()).single.netWorth, -500000);
  });

  test('watchRecentSnapshots devuelve los del rango, cronológico', () async {
    final now = DateTime.now();
    final thisMonth = DateTime(now.year, now.month);
    final lastMonth = DateTime(now.year, now.month - 1);
    final old = DateTime(now.year, now.month - 20); // fuera de la ventana de 12
    await repo.recordSnapshot(thisMonth, 1200000);
    await repo.recordSnapshot(lastMonth, 1000000);
    await repo.recordSnapshot(old, 500000);

    final snaps = await repo.watchRecentSnapshots(months: 12).first;
    expect(snaps.map((s) => s.netWorth).toList(), [1000000, 1200000]); // viejo→nuevo
    expect(snaps.any((s) => s.month == NetWorthRepository.monthKey(old)),
        isFalse); // el de hace 20 meses queda fuera
  });
}
