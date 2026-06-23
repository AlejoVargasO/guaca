import 'package:flutter/material.dart';
import 'package:guaca/features/reports/presentation/widgets/buckets_card.dart';
import 'package:guaca/features/reports/presentation/widgets/category_pie_card.dart';
import 'package:guaca/features/reports/presentation/widgets/debt_burndown_card.dart';
import 'package:guaca/features/reports/presentation/widgets/monthly_bars_card.dart';
import 'package:guaca/features/reports/presentation/widgets/reference_rates_card.dart';

/// Pantalla de Reportes (Fase 6): gastos por categoría, flujo de 6 meses,
/// burndown de deuda y tasas de referencia (usura/UVT). Se abre desde Inicio.
class ReportsScreen extends StatelessWidget {
  const ReportsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Reportes')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: const [
          CategoryPieCard(),
          SizedBox(height: 12),
          BucketsCard(),
          SizedBox(height: 12),
          MonthlyBarsCard(),
          SizedBox(height: 12),
          DebtBurndownCard(),
          SizedBox(height: 12),
          ReferenceRatesCard(),
        ],
      ),
    );
  }
}
