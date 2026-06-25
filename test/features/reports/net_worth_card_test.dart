import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/features/reports/presentation/reports_providers.dart';
import 'package:guaca/features/reports/presentation/widgets/net_worth_card.dart';

NetWorthSnapshot _snap(DateTime month, int netWorth) => NetWorthSnapshot(
      id: month.month,
      month: month,
      netWorth: netWorth,
      capturedAt: month,
    );

Future<void> _pump(WidgetTester tester, List<NetWorthSnapshot> snaps) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        netWorthSnapshotsProvider.overrideWith((ref) => Stream.value(snaps)),
      ],
      child: const MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: NetWorthCard())),
      ),
    ),
  );
  await tester.pump();
}

void main() {
  setUpAll(() => initializeDateFormatting('es', null));

  testWidgets('sin snapshots: no muestra la tarjeta', (tester) async {
    await _pump(tester, const []);
    expect(find.text('Tu patrimonio en el tiempo'), findsNothing);
  });

  testWidgets('un solo mes: muestra el valor y el mensaje de "se irá dibujando"',
      (tester) async {
    await _pump(tester, [_snap(DateTime(2026, 6), 1430000)]);
    expect(find.text('Tu patrimonio en el tiempo'), findsOneWidget);
    expect(find.text(r'$1.430.000'), findsOneWidget);
    expect(find.textContaining('se irá dibujando'), findsOneWidget);
  });

  testWidgets('meses consecutivos: el delta se rotula "este mes"',
      (tester) async {
    await _pump(tester, [
      _snap(DateTime(2026, 5), 1000000),
      _snap(DateTime(2026, 6), 1200000),
    ]);
    expect(find.text(r'$1.200.000'), findsOneWidget);
    expect(find.textContaining('este mes'), findsOneWidget);
    expect(find.textContaining('se irá dibujando'), findsNothing); // hay tendencia
  });

  testWidgets('hueco de meses: NO dice "este mes", dice "desde …"',
      (tester) async {
    await _pump(tester, [
      _snap(DateTime(2026, 3), 1000000),
      _snap(DateTime(2026, 6), 1430000), // saltó abril y mayo
    ]);
    expect(find.textContaining('este mes'), findsNothing);
    expect(find.textContaining('desde'), findsOneWidget); // "desde marzo"
  });
}
