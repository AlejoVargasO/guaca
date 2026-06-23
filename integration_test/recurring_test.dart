import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import 'package:guaca/core/database/tables/recurring_rules_table.dart';
import 'package:guaca/core/database/tables/transactions_table.dart';
import 'package:guaca/features/recurring/data/recurring_rule_repository.dart';
import 'package:guaca/features/recurring/presentation/widgets/recurring_summary_card.dart';

import 'robot.dart';

/// Verificación visual de la Oleada 1 (recurrencias + pago-a-tercero). Siembra
/// una recurrencia sobre la BD de demo y recorre las pantallas nuevas dejando
/// capturas en `build/screenshots/`.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('oleada1: recurrencias y pago a un tercero', (tester) async {
    final db = await seededDemoDatabase();
    final accounts = await db.select(db.accounts).get();
    final banco = accounts.firstWhere((a) => a.name == 'Bancolombia').id;
    // Una recurrencia (recordatorio) que vence este mes, para poblar la tarjeta.
    await RecurringRuleRepository(db).createRule(
      name: 'Arriendo',
      type: TransactionType.expense,
      amount: 1200000,
      accountId: banco,
      frequency: RecurringFrequency.mensual,
      dayOfMonth: 25,
      startDate: DateTime(2026, 6, 25),
    );

    await pumpGuaca(tester, db: db);

    // --- Pago a un tercero (S4) en el sheet de movimiento ---
    await tapText(tester, 'Movimiento'); // FAB extendido
    await tapText(tester, 'Transfer.'); // segmento de transferencia
    await tester.ensureVisible(find.text('El destino es una cuenta mía'));
    await shoot(binding, tester, '01_transferencia_toggle');

    // Volver al segmento Gasto: aparece el campo de destinatario.
    await tapText(tester, 'Gasto');
    await tester.ensureVisible(find.text('¿A quién le pagaste? (opcional)'));
    await shoot(binding, tester, '02_gasto_destinatario');

    // Cerrar el sheet sin guardar.
    Navigator.of(tester.element(find.text('Guardar movimiento'))).pop();
    await tester.pumpAndSettle();

    // --- Tarjeta "Pagos fijos" en el Inicio ---
    final card = find.byType(RecurringSummaryCard);
    await tester.scrollUntilVisible(card, 200,
        scrollable: find.byType(Scrollable).first);
    await shoot(binding, tester, '03_inicio_pagos_fijos');

    // Abrir la pantalla de gestión desde el "Ver" de esa tarjeta.
    await tester.tap(find.descendant(of: card, matching: find.text('Ver')));
    await tester.pumpAndSettle();
    await shoot(binding, tester, '04_pantalla_pagos_fijos');

    // Form-sheet "Nuevo pago fijo".
    await tapText(tester, 'Pago fijo'); // FAB
    await shoot(binding, tester, '05_form_nuevo_pago_fijo');
  });
}
