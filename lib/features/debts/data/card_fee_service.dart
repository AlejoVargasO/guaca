import 'package:drift/drift.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/default_categories.dart';
import 'package:guaca/core/database/tables/categories_table.dart';
import 'package:guaca/core/database/tables/credits_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/debts/data/credit_repository.dart';
import 'package:guaca/features/debts/domain/card_fee.dart';
import 'package:guaca/features/transactions/data/transaction_repository.dart';

/// Cobra automáticamente la **cuota de manejo** mensual de cada tarjeta activa que
/// la tenga configurada. Se invoca al abrir/retomar la app, junto al motor de
/// recurrencias.
///
/// Cada cobro es un GASTO en la tarjeta (sube la deuda y cuenta en
/// presupuesto/cubos), creado vía [TransactionRepository] (única ruta que ajusta
/// el saldo). Hace catch-up de los meses perdidos. Es **idempotente**: avanza
/// `cuotaManejoNextCharge` tras CADA cargo, así reabrir la app —o un fallo a mitad
/// del catch-up— no duplica cobros ya hechos.
class CardFeeService {
  final CreditRepository _credits;
  final TransactionRepository _transactions;
  final AppDatabase _db;

  /// Gancho **accesorio** invocado tras commitear cada cargo (misma forma que
  /// `RecurringEngineService.onExpenseCreated`): el provider lo cablea al aviso
  /// de presupuesto/gustos — la cuota de manejo es un gasto 100% automático y
  /// sin esto cruzaba el tope en silencio (auditoría final M11). No debe lanzar
  /// (quien lo cablea lo envuelve en try/catch).
  final Future<void> Function(int? categoryId, DateTime date)? onExpenseCreated;

  CardFeeService(
    this._credits,
    this._transactions,
    this._db, {
    this.onExpenseCreated,
  });

  /// Pasada en curso, si la hay. Boot y resume pueden invocar el barrido casi a la
  /// vez; sin esto, la segunda leería el mismo `cuotaManejoNextCharge` viejo (antes
  /// de que la primera lo avanzara) y **recobraría** la cuota. La segunda llamada
  /// espera el mismo Future en vez de re-correr (revisión Slice 2).
  Future<int>? _inFlight;

  /// Procesa los cobros de cuota de manejo vencidos a [today]. Devuelve cuántos
  /// gastos creó. Serializado: dos llamadas solapadas comparten una sola pasada.
  Future<int> chargeDueCardFees({required DateTime today}) {
    return _inFlight ??= _run(
      today: today,
    ).whenComplete(() => _inFlight = null);
  }

  Future<int> _run({required DateTime today}) async {
    final cards = await _credits.watchActiveCredits().first;
    final pending = [
      for (final c in cards)
        if (c.type == CreditType.creditCard &&
            (c.cuotaManejo ?? 0) > 0 &&
            c.cuotaManejoNextCharge != null)
          c,
    ];
    if (pending.isEmpty) return 0;

    final categoryId = await _feeCategoryId();
    var created = 0;
    for (final c in pending) {
      final result = dueCuotaManejoCharges(
        nextCharge: c.cuotaManejoNextCharge!,
        chargeDay: cuotaManejoChargeDay(c.cutDay),
        today: today,
      );
      if (result.dueDates.isEmpty) continue;
      // Atómico: los cargos del catch-up Y el avance de `cuotaManejoNextCharge`
      // commitean juntos. Si el proceso muere a mitad, se revierte TODO y no queda
      // un cargo con el calendario sin avanzar (que se recobraría al reabrir).
      // `createTransaction` anida como savepoint dentro de esta transacción. Cada
      // cuota se fecha en SU propio mes (catch-up), igual que el auto-registro de
      // recurrencias (`_materializeAll`): un hueco de 2 meses crea 2 cargos.
      await _db.transaction(() async {
        for (final date in result.dueDates) {
          await _transactions.createTransaction(
            type: TransactionType.expense,
            amount: c.cuotaManejo!,
            creditId: c.id,
            categoryId: categoryId,
            date: date,
            note: 'Cuota de manejo',
          );
        }
        await _credits.setCuotaManejoNextCharge(c.id, result.nextCharge);
      });
      // El aviso va FUERA de la transacción: los cargos ya son definitivos.
      for (final date in result.dueDates) {
        await onExpenseCreated?.call(categoryId, date);
      }
      created += result.dueDates.length;
    }
    return created;
  }

  /// Id de la categoría "Comisiones y cargos" (gasto, no archivada). `null` si el
  /// usuario la borró/archivó: el cargo queda sin categoría en vez de fallar.
  Future<int?> _feeCategoryId() async {
    final rows =
        await (_db.select(_db.categories)
              ..where(
                (cat) =>
                    cat.name.equals(kFeeCategoryName) &
                    cat.kind.equalsValue(CategoryKind.expense) &
                    cat.archived.equals(false),
              )
              ..limit(1))
            .get();
    return rows.isEmpty ? null : rows.first.id;
  }
}
