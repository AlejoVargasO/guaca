import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/core/database/tables/categories_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/categories/data/category_repository.dart';
import 'package:guaca/features/reports/domain/bucket_breakdown.dart';
import 'package:guaca/features/transactions/data/transaction_repository.dart';

void main() {
  group('computeBucketReport', () {
    test('reparte gastos por cubo, suma los traslados a ahorro y separa lo '
        'sin clasificar', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final tx = TransactionRepository(db);
      final cats = CategoryRepository(db);

      final efectivo = await db.into(db.accounts).insert(
            AccountsCompanion.insert(name: 'Efectivo', type: AccountType.efectivo),
          );
      final ahorro = await db.into(db.accounts).insert(
            AccountsCompanion.insert(name: 'Ahorros', type: AccountType.ahorro),
          );
      final ahorro2 = await db.into(db.accounts).insert(
            AccountsCompanion.insert(name: 'Ahorros 2', type: AccountType.ahorro),
          );
      final banco = await db.into(db.accounts).insert(
            AccountsCompanion.insert(
                name: 'Banco', type: AccountType.cuentaBancaria),
          );

      // Categorías sembradas: Mercado=necesidad, Restaurantes=gusto, Otros=null.
      final seeded = await db.select(db.categories).get();
      final needCat = seeded.firstWhere((c) => c.name == 'Mercado');
      final wantCat = seeded.firstWhere((c) => c.name == 'Restaurantes');
      final otrosCat = seeded.firstWhere(
          (c) => c.kind == CategoryKind.expense && c.name == 'Otros');
      expect(needCat.bucket, CategoryBucket.need);
      expect(wantCat.bucket, CategoryBucket.want);
      expect(otrosCat.bucket, isNull);

      // Una categoría de gasto marcada como "ahorro" (p. ej. ahorro programado).
      final saveCatId = await cats.createCategory(
        name: 'Ahorro programado',
        kind: CategoryKind.expense,
        icon: 'otros',
        color: 0xFF000000,
        bucket: CategoryBucket.save,
      );

      Future<void> add(int amount, int? categoryId) => tx.createTransaction(
            type: TransactionType.expense,
            amount: amount,
            accountId: efectivo,
            categoryId: categoryId,
            date: DateTime(2026, 6, 10),
          );

      await add(500000, needCat.id); // necesidad
      await add(300000, wantCat.id); // gusto
      await add(100000, otrosCat.id); // sin clasificar
      await add(50000, saveCatId); // ahorro (vía categoría)
      // Ingreso: no entra en ningún cubo (es el denominador, que pasamos aparte).
      await tx.createTransaction(
        type: TransactionType.income,
        amount: 2000000,
        accountId: efectivo,
        categoryId: null,
        date: DateTime(2026, 6, 1),
      );
      // Traslado a ahorro: cuenta como ahorro.
      await tx.createTransfer(
        amount: 200000,
        fromAccountId: efectivo,
        toAccountId: ahorro,
        date: DateTime(2026, 6, 5),
      );
      // Traslado ahorro→ahorro: NO cuenta (solo reacomoda).
      await tx.createTransfer(
        amount: 70000,
        fromAccountId: ahorro,
        toAccountId: ahorro2,
        date: DateTime(2026, 6, 6),
      );
      // Traslado a una cuenta NO de ahorro: NO cuenta.
      await tx.createTransfer(
        amount: 90000,
        fromAccountId: efectivo,
        toAccountId: banco,
        date: DateTime(2026, 6, 7),
      );

      final views = await tx.watchMonth(2026, 6).first;
      final report = computeBucketReport(
        views: views,
        income: 2000000,
        preset: BucketPreset.fiftyThirtyTwenty,
      );

      expect(report.needs.amount, 500000);
      expect(report.wants.amount, 300000);
      expect(report.savings.amount, 250000); // 50.000 categoría + 200.000 traslado
      expect(report.unclassified, 100000);

      // Fracciones del ingreso y comparación con lo recomendado.
      expect(report.needs.actualFraction, 0.25);
      expect(report.needs.recommendedFraction, 0.50);
      expect(report.needs.recommendedAmount, 1000000);
      expect(report.needs.progress, 0.5); // 0.25 / 0.50
      expect(report.needs.level, BucketLevel.onTarget); // 0.25 <= 0.50

      // Ahorro: piso. 0.125 < 0.20 → "ojo".
      expect(report.savings.actualFraction, 0.125);
      expect(report.savings.level, BucketLevel.attention);
    });

    test('sin ingreso: sin porcentajes, todo onTarget y progress nulo', () {
      final report = computeBucketReport(
        views: const [],
        income: null,
        preset: BucketPreset.fiftyThirtyTwenty,
      );
      expect(report.hasIncome, isFalse);
      expect(report.isEmpty, isTrue);
      expect(report.needs.actualFraction, isNull);
      expect(report.needs.progress, isNull);
      expect(report.needs.level, BucketLevel.onTarget);
      expect(report.savings.level, BucketLevel.onTarget);
    });

    test('necesidades por encima de lo recomendado dispara "ojo"', () async {
      final db = AppDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final tx = TransactionRepository(db);
      final efectivo = await db.into(db.accounts).insert(
            AccountsCompanion.insert(name: 'Efectivo', type: AccountType.efectivo),
          );
      final needCat =
          (await db.select(db.categories).get()).firstWhere((c) => c.name == 'Mercado');
      await tx.createTransaction(
        type: TransactionType.expense,
        amount: 700000,
        accountId: efectivo,
        categoryId: needCat.id,
        date: DateTime(2026, 6, 10),
      );
      final views = await tx.watchMonth(2026, 6).first;
      final report = computeBucketReport(
        views: views,
        income: 1000000,
        preset: BucketPreset.fiftyThirtyTwenty,
      );
      expect(report.needs.actualFraction, 0.7); // > 0.50 recomendado
      expect(report.needs.level, BucketLevel.attention);
      expect(report.needs.progress, 1.0); // topado a 1
    });
  });

  group('BucketPreset', () {
    test('70/20/10 cambia las fracciones recomendadas', () {
      const p = BucketPreset.seventyTwentyTen;
      expect(p.recommendedFor(CategoryBucket.need), 0.70);
      expect(p.recommendedFor(CategoryBucket.want), 0.20);
      expect(p.recommendedFor(CategoryBucket.save), 0.10);
      expect(p.label, '70/20/10');
    });

    test('fromName cae a 50/30/20 si el texto es inválido o nulo', () {
      expect(BucketPreset.fromName('seventyTwentyTen'),
          BucketPreset.seventyTwentyTen);
      expect(BucketPreset.fromName(null), BucketPreset.fiftyThirtyTwenty);
      expect(BucketPreset.fromName('xx'), BucketPreset.fiftyThirtyTwenty);
    });
  });
}
