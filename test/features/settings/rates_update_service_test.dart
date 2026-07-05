import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/features/debts/data/financial_parameters_repository.dart';
import 'package:guaca/features/settings/data/rates_update_service.dart';
import 'package:guaca/features/settings/data/settings_repository.dart';

void main() {
  final today = DateTime(2026, 7, 5);

  const sample = '''
[
 {"modalidad":"CONSUMO Y ORDINARIO","interes_bancario_corriente":"16.24%","vigencia_desde":"2026-07-01T00:00:00.000","vigencia_hasta":"2026-07-31T00:00:00.000"},
 {"modalidad":"CONSUMO Y ORDINARIO","interes_bancario_corriente":"16.90%","vigencia_desde":"2026-06-01T00:00:00.000","vigencia_hasta":"2026-06-30T00:00:00.000"},
 {"modalidad":"CONSUMO BAJO MONTO","interes_bancario_corriente":"43.99%","vigencia_desde":"2026-01-01T00:00:00.000","vigencia_hasta":"2026-12-31T00:00:00.000"},
 {"modalidad":"MICROCREDITO","interes_bancario_corriente":"50.00%","vigencia_desde":"2026-07-01T00:00:00.000"}
]
''';

  group('parseTibcRows', () {
    test(
      'toma la certificación más reciente vigente y aplica usura = 1,5×',
      () {
        final rates = RatesUpdateService.parseTibcRows(sample, today: today)!;
        // Consumo: TIBC 16,24% (julio, no la de junio) → usura 24,36%.
        expect(rates.consumoEa, closeTo(0.2436, 1e-9));
        expect(rates.vigenciaDesde, DateTime(2026, 7, 1));
        // Bajo monto: TIBC 43,99% → usura 65,985%.
        expect(rates.bajoMontoEa, closeTo(0.65985, 1e-9));
      },
    );

    test('ignora una certificación futura (aún no rige)', () {
      const withFuture = '''
[
 {"modalidad":"CONSUMO Y ORDINARIO","interes_bancario_corriente":"99.00%","vigencia_desde":"2026-08-01T00:00:00.000"},
 {"modalidad":"CONSUMO Y ORDINARIO","interes_bancario_corriente":"16.24%","vigencia_desde":"2026-07-01T00:00:00.000"}
]
''';
      final rates = RatesUpdateService.parseTibcRows(withFuture, today: today)!;
      expect(rates.consumoEa, closeTo(0.2436, 1e-9));
    });

    test('descarta valores corruptos o fuera del rango sano', () {
      // "999%" (fuera de rango) y "abc" (no numérico) no deben pisar nada;
      // sin fila usable de consumo el resultado es null.
      const garbage = '''
[
 {"modalidad":"CONSUMO Y ORDINARIO","interes_bancario_corriente":"999%","vigencia_desde":"2026-07-01T00:00:00.000"},
 {"modalidad":"CONSUMO Y ORDINARIO","interes_bancario_corriente":"abc","vigencia_desde":"2026-06-01T00:00:00.000"}
]
''';
      expect(RatesUpdateService.parseTibcRows(garbage, today: today), isNull);
    });

    test('cuerpo que no es JSON de lista → null (no lanza)', () {
      expect(RatesUpdateService.parseTibcRows('<html>', today: today), isNull);
      expect(RatesUpdateService.parseTibcRows('{"a":1}', today: today), isNull);
    });

    test('acepta coma decimal por si el portal cambia el formato', () {
      const comma = '''
[{"modalidad":"CONSUMO Y ORDINARIO","interes_bancario_corriente":"16,24%","vigencia_desde":"2026-07-01T00:00:00.000"}]
''';
      final rates = RatesUpdateService.parseTibcRows(comma, today: today)!;
      expect(rates.consumoEa, closeTo(0.2436, 1e-9));
    });
  });

  group('updateNow / maybeAutoUpdate', () {
    late AppDatabase db;
    late FinancialParametersRepository parameters;
    late SettingsRepository settings;

    setUp(() {
      db = AppDatabase(NativeDatabase.memory());
      parameters = FinancialParametersRepository(db);
      settings = SettingsRepository(db);
    });

    tearDown(() => db.close());

    Future<double?> storedValue(String key) async {
      final rows = await (db.select(
        db.financialParameters,
      )..where((p) => p.key.equals(key))).get();
      if (rows.isEmpty) return null;
      rows.sort((a, b) => a.effectiveFrom.compareTo(b.effectiveFrom));
      return rows.last.value;
    }

    test('updateNow escribe la usura vigente en los parámetros', () async {
      final service = RatesUpdateService(
        parameters,
        settings,
        fetch: (_) async => sample,
      );
      final rates = await service.updateNow(now: today);

      expect(rates, isNotNull);
      expect(await storedValue('usura.consumo'), closeTo(0.2436, 1e-9));
      expect(await storedValue('usura.bajo_monto'), closeTo(0.65985, 1e-9));
    });

    test('updateNow con la red caída devuelve null y no toca la BD', () async {
      final service = RatesUpdateService(
        parameters,
        settings,
        fetch: (_) async => throw Exception('sin red'),
      );
      expect(await service.updateNow(now: today), isNull);
      // Solo quedan las tasas SEMBRADAS (ninguna del servicio con fecha jul-1).
      final rows = await (db.select(
        db.financialParameters,
      )..where((p) => p.effectiveFrom.equals(DateTime(2026, 7, 1)))).get();
      expect(rows, isEmpty);
    });

    test(
      'maybeAutoUpdate respeta el opt-in (apagado = ni una consulta)',
      () async {
        var calls = 0;
        final service = RatesUpdateService(
          parameters,
          settings,
          fetch: (_) {
            calls++;
            return Future.value(sample);
          },
        );
        await service.maybeAutoUpdate(now: today);
        expect(calls, 0);

        await settings.setRatesAutoUpdate(true);
        await service.maybeAutoUpdate(now: today);
        expect(calls, 1);
        expect(await storedValue('usura.consumo'), closeTo(0.2436, 1e-9));
      },
    );

    test('maybeAutoUpdate consulta máximo una vez al día', () async {
      var calls = 0;
      final service = RatesUpdateService(
        parameters,
        settings,
        fetch: (_) {
          calls++;
          return Future.value(sample);
        },
      );
      await settings.setRatesAutoUpdate(true);
      await service.maybeAutoUpdate(now: today);
      await service.maybeAutoUpdate(now: today.add(const Duration(hours: 3)));
      expect(calls, 1); // el mismo día no martilla la API

      await service.maybeAutoUpdate(now: today.add(const Duration(days: 1)));
      expect(calls, 2); // al día siguiente sí reintenta
    });

    test('el intento fallido también cuenta para el tope diario', () async {
      var calls = 0;
      final service = RatesUpdateService(
        parameters,
        settings,
        fetch: (_) {
          calls++;
          throw Exception('sin red');
        },
      );
      await settings.setRatesAutoUpdate(true);
      await service.maybeAutoUpdate(now: today);
      await service.maybeAutoUpdate(now: today);
      expect(calls, 1); // sin red hoy → reintento mañana, no en cada arranque
    });
  });
}
