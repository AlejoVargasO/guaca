import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:guaca/features/debts/data/financial_parameters_repository.dart';
import 'package:guaca/features/settings/data/settings_repository.dart';

/// Usura vigente derivada de la certificación TIBC de la Superfinanciera.
/// Valores como fracción E.A. (0.2436 = 24,36%).
class UsuraRates {
  final double consumoEa;
  final double? bajoMontoEa;
  final DateTime vigenciaDesde;

  const UsuraRates({
    required this.consumoEa,
    this.bajoMontoEa,
    required this.vigenciaDesde,
  });
}

/// Actualización OPCIONAL de las tasas de usura por internet.
///
/// Consulta el dataset público oficial de la Superintendencia Financiera en
/// datos.gov.co (`pare-7x5i`: "Tasa de interés bancario corriente - TIBC",
/// certificación mensual) y deriva la usura con la fórmula legal
/// (usura = TIBC × 1,5) para las dos modalidades que usa Guaca.
///
/// Privacidad (política §9: transmisión = opt-in explícito):
/// - APAGADA por defecto; el usuario la enciende en Ajustes.
/// - Es una consulta de SOLO LECTURA de datos públicos: no viaja ningún dato
///   del usuario (equivale a abrir una página pública del Estado).
/// - Falla en silencio (sin internet, API caída): la app sigue local-first y
///   las tasas se pueden editar a mano como siempre.
///
/// La UVT queda manual a propósito: cambia UNA vez al año (resolución DIAN)
/// y no tiene dataset oficial en datos.gov.co.
class RatesUpdateService {
  final FinancialParametersRepository _parameters;
  final SettingsRepository _settings;

  /// Trae el cuerpo del recurso (inyectable en tests). El default usa
  /// HttpClient de dart:io — sin dependencias nuevas.
  final Future<String> Function(Uri) _fetch;

  RatesUpdateService(
    this._parameters,
    this._settings, {
    Future<String> Function(Uri)? fetch,
  }) : _fetch = fetch ?? _httpGet;

  /// Dataset oficial TIBC de la SFC en el portal de datos abiertos.
  static final Uri datasetUri = Uri.https(
    'www.datos.gov.co',
    '/resource/pare-7x5i.json',
    {r'$order': 'vigencia_desde DESC', r'$limit': '80'},
  );

  static const _modalidadConsumo = 'CONSUMO Y ORDINARIO';
  static const _modalidadBajoMonto = 'CONSUMO BAJO MONTO';

  /// Multiplicador legal: usura = 1,5 × interés bancario corriente.
  static const _usuraFactor = 1.5;

  /// Consulta y aplica la usura vigente. Devuelve las tasas aplicadas, o
  /// `null` si no se pudo (sin red, API caída, datos raros) — NUNCA lanza.
  Future<UsuraRates?> updateNow({DateTime? now}) async {
    final today = now ?? DateTime.now();
    try {
      final body = await _fetch(datasetUri);
      final rates = parseTibcRows(body, today: today);
      if (rates == null) return null;

      await _parameters.setParameter(
        key: 'usura.consumo',
        effectiveFrom: rates.vigenciaDesde,
        value: rates.consumoEa,
        label: 'Usura consumo',
      );
      if (rates.bajoMontoEa != null) {
        await _parameters.setParameter(
          key: 'usura.bajo_monto',
          effectiveFrom: rates.vigenciaDesde,
          value: rates.bajoMontoEa!,
          label: 'Usura bajo monto',
        );
      }
      return rates;
    } catch (_) {
      return null;
    }
  }

  /// Hook de arranque: corre [updateNow] solo si el usuario ACTIVÓ la
  /// actualización y no se ha consultado hoy (máx. 1 intento al día — la
  /// certificación es mensual, más seguido no aporta). Nunca lanza.
  Future<void> maybeAutoUpdate({DateTime? now}) async {
    final today = now ?? DateTime.now();
    try {
      if (!await _settings.isRatesAutoUpdateEnabled()) return;
      final last = await _settings.lastRatesCheck();
      if (last != null &&
          last.year == today.year &&
          last.month == today.month &&
          last.day == today.day) {
        return;
      }
      await updateNow(now: today);
      // Marca el INTENTO (exitoso o no): sin red hoy, se reintenta mañana en
      // vez de martillar la API en cada arranque del día.
      await _settings.setLastRatesCheck(today);
    } catch (_) {
      // Accesorio: jamás afecta el arranque.
    }
  }

  /// Interpreta las filas TIBC y deriva la usura vigente HOY. Pura y estática
  /// para probarla sin red ni BD. `null` si no hay fila usable de consumo.
  ///
  /// Reglas: por modalidad se toma la certificación más reciente con
  /// `vigencia_desde` ≤ hoy; el valor viene como porcentaje ("16.24%"); se
  /// descartan valores fuera de un rango sano (TIBC 3%–60% E.A.) para que un
  /// dato corrupto del portal jamás pise las tasas del usuario.
  static UsuraRates? parseTibcRows(String jsonBody, {required DateTime today}) {
    final List<dynamic> rows;
    try {
      final decoded = jsonDecode(jsonBody);
      if (decoded is! List) return null;
      rows = decoded;
    } on FormatException {
      return null;
    }

    ({double ibc, DateTime desde})? best(String modalidad) {
      ({double ibc, DateTime desde})? found;
      for (final row in rows) {
        if (row is! Map || row['modalidad'] != modalidad) continue;
        final desde = DateTime.tryParse(
          row['vigencia_desde']?.toString() ?? '',
        );
        final ibc = _parsePercent(row['interes_bancario_corriente']);
        if (desde == null || ibc == null) continue;
        if (desde.isAfter(today)) continue; // certificación futura: aún no rige
        if (ibc < 0.03 || ibc > 0.60) continue; // fuera de rango sano
        if (found == null || desde.isAfter(found.desde)) {
          found = (ibc: ibc, desde: desde);
        }
      }
      return found;
    }

    final consumo = best(_modalidadConsumo);
    if (consumo == null) return null;
    final bajoMonto = best(_modalidadBajoMonto);

    return UsuraRates(
      consumoEa: consumo.ibc * _usuraFactor,
      bajoMontoEa: bajoMonto == null ? null : bajoMonto.ibc * _usuraFactor,
      vigenciaDesde: consumo.desde,
    );
  }

  /// "16.24%" → 0.1624. `null` si no es un porcentaje interpretable.
  static double? _parsePercent(Object? raw) {
    final s = raw?.toString().replaceAll('%', '').replaceAll(',', '.').trim();
    if (s == null || s.isEmpty) return null;
    final pct = double.tryParse(s);
    return pct == null ? null : pct / 100;
  }

  static Future<String> _httpGet(Uri uri) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.getUrl(uri);
      final response = await request.close().timeout(
        const Duration(seconds: 12),
      );
      if (response.statusCode != 200) {
        throw HttpException('HTTP ${response.statusCode}', uri: uri);
      }
      return response
          .transform(utf8.decoder)
          .join()
          .timeout(const Duration(seconds: 12));
    } finally {
      client.close();
    }
  }
}
