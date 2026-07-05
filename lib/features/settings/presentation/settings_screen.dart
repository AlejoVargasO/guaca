import 'dart:io';

import 'package:file_selector/file_selector.dart' as fs;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import 'package:guaca/core/diagnostics/diagnostic_providers.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/security/app_lock.dart';
import 'package:guaca/core/tutorial/tutorial_keys.dart';
import 'package:guaca/core/money/money_input.dart';
import 'package:guaca/features/categories/presentation/category_management_screen.dart';
import 'package:guaca/features/debts/presentation/debt_format.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:guaca/features/recurring/presentation/recurring_providers.dart';
import 'package:guaca/features/reports/domain/bucket_breakdown.dart';
import 'package:guaca/features/reports/presentation/reports_providers.dart';
import 'package:guaca/features/settings/data/backup_service.dart';
import 'package:guaca/features/settings/presentation/settings_providers.dart';

/// Pantalla de Ajustes: un hogar para el ingreso manual, las tasas de referencia
/// (usura/UVT actualizables a mano — H12), la gestión de categorías y la
/// exportación/respaldo de datos. Antes no existía esta pantalla.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => const SettingsScreen()));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final manualIncome = ref.watch(manualMonthlyIncomeProvider).value;
    final derivedIncome = ref.watch(derivedMonthlyIncomeProvider);
    final usuraConsumo = ref.watch(usuraConsumoProvider).value;
    final usuraBajo = ref.watch(usuraBajoMontoProvider).value;
    final uvt = ref.watch(uvtProvider).value;
    final gmfRate = ref.watch(gmfRateProvider).value;
    final bucketPreset =
        ref.watch(bucketPresetProvider).value ?? BucketPreset.fiftyThirtyTwenty;

    return Scaffold(
      appBar: AppBar(title: const Text('Ajustes')),
      body: ListView(
        children: [
          _SectionTitle('Tu ingreso'),
          ListTile(
            leading: const Icon(Icons.account_balance_wallet_outlined),
            title: const Text('Ingreso mensual'),
            subtitle: Text(
              manualIncome != null
                  ? '${Money(manualIncome).format()} (fijado a mano)'
                  : derivedIncome != null
                  ? '${Money(derivedIncome).format()} (estimado de tus movimientos)'
                  : 'Sin definir',
            ),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => _editIncome(context, ref, manualIncome),
          ),
          ListTile(
            leading: const Icon(Icons.donut_small_outlined),
            title: const Text('Modelo 50/30/20'),
            subtitle: Text(
              bucketPreset == BucketPreset.fiftyThirtyTwenty
                  ? '50/30/20 — equilibrado'
                  : '70/20/10 — para ingresos ajustados',
            ),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => _editBucketPreset(context, ref, bucketPreset),
          ),

          const Divider(),
          _SectionTitle('Tasas de referencia (Colombia)'),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'La usura puede actualizarse sola (abajo). La UVT cambia una vez '
              'al año (DIAN): esa sí actualízala a mano.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          // Opt-in EXPLÍCITO (política §9): apagado por defecto; al encender
          // consulta de una vez y da retroalimentación. Es lectura de datos
          // públicos (datos.gov.co) — ningún dato del usuario sale del
          // teléfono.
          SwitchListTile(
            secondary: const Icon(Icons.cloud_download_outlined),
            title: const Text('Actualizar la usura por internet'),
            subtitle: const Text(
              'Consulta la tasa oficial (datos.gov.co) una vez al día al '
              'abrir la app. No envía ningún dato tuyo.',
            ),
            value: ref.watch(ratesAutoUpdateProvider).value ?? false,
            onChanged: (v) => _toggleRatesAutoUpdate(context, ref, v),
          ),
          _RateTile(
            label: 'Usura de consumo y ordinario',
            valueText: usuraConsumo != null ? formatEa(usuraConsumo) : '—',
            onTap: () => _editRate(
              context,
              ref,
              key: 'usura.consumo',
              label: 'Usura consumo',
              current: usuraConsumo,
              isRate: true,
            ),
          ),
          _RateTile(
            label: 'Usura de crédito de bajo monto',
            valueText: usuraBajo != null ? formatEa(usuraBajo) : '—',
            onTap: () => _editRate(
              context,
              ref,
              key: 'usura.bajo_monto',
              label: 'Usura bajo monto',
              current: usuraBajo,
              isRate: true,
            ),
          ),
          _RateTile(
            label: 'UVT',
            valueText: uvt != null ? Money(uvt.round()).format() : '—',
            onTap: () => _editRate(
              context,
              ref,
              key: 'uvt',
              label: 'UVT',
              current: uvt,
              isRate: false,
            ),
          ),
          _RateTile(
            label: '4×1000 (GMF)',
            valueText: gmfRate != null ? _formatPct(gmfRate) : '—',
            onTap: () => _editRate(
              context,
              ref,
              key: 'gmf.rate',
              label: '4×1000 (GMF)',
              current: gmfRate,
              isRate: true,
              rateSuffix: '%',
            ),
          ),

          const Divider(),
          _SectionTitle('Datos'),
          ListTile(
            leading: const Icon(Icons.category_outlined),
            title: const Text('Categorías'),
            subtitle: const Text('Crear, editar, archivar y reordenar'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => CategoryManagementScreen.open(context),
          ),
          // Bloqueo de la app (huella/cara o PIN del sistema). Tres estados de
          // soporte: comprobando (sin afirmar en falso), soportado, y sin
          // soporte — donde APAGAR sigue permitido para no dejar un bloqueo
          // atascado en la BD (review F3).
          Builder(
            builder: (context) {
              final supported = ref.watch(appLockSupportedProvider).value;
              final enabled = ref.watch(appLockEnabledProvider).value ?? false;
              final subtitle = switch (supported) {
                null => 'Comprobando…',
                true => 'Pide tu huella o el PIN del teléfono al abrir',
                false =>
                  enabled
                      ? 'Tu teléfono ya no puede autenticar: apaga el bloqueo'
                      : 'Tu teléfono no tiene huella ni PIN configurado',
              };
              return SwitchListTile(
                secondary: const Icon(Icons.fingerprint),
                title: const Text('Bloquear la app'),
                subtitle: Text(subtitle),
                value: enabled,
                onChanged: (supported == true || enabled)
                    ? (v) => _toggleAppLock(context, ref, v)
                    : null,
              );
            },
          ),
          ListTile(
            leading: const Icon(Icons.table_view_outlined),
            title: const Text('Exportar movimientos (CSV)'),
            subtitle: const Text('Para abrir en Excel o Google Sheets'),
            onTap: () => _exportCsv(context, ref),
          ),
          ListTile(
            leading: const Icon(Icons.backup_outlined),
            title: const Text('Exportar copia completa (JSON)'),
            subtitle: const Text(
              'Guarda o comparte una copia de todos tus datos',
            ),
            onTap: () => _exportJson(context, ref),
          ),
          ListTile(
            leading: const Icon(Icons.settings_backup_restore),
            title: const Text('Restaurar copia (JSON)'),
            // N19 cerrado: exportar → cambiar de teléfono → restaurar.
            subtitle: const Text(
              'Reemplaza los datos actuales por los de un respaldo',
            ),
            onTap: () => _restoreJson(context, ref),
          ),

          const Divider(),
          _SectionTitle('Ayuda'),
          ListTile(
            leading: const Icon(Icons.school_outlined),
            title: const Text('Ver el tutorial'),
            subtitle: const Text('Un recorrido guiado por la app'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () {
              // Cierra Ajustes para volver al Inicio y pide el tour allí.
              Navigator.of(context).pop();
              ref.read(tutorialReplayRequestProvider.notifier).request();
            },
          ),
          ListTile(
            leading: const Icon(Icons.bug_report_outlined),
            title: const Text('Informe de diagnóstico'),
            subtitle: const Text(
              'Si algo falla, envíanos los errores técnicos',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => _diagnosticReport(context, ref),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Future<void> _editIncome(
    BuildContext context,
    WidgetRef ref,
    int? current,
  ) async {
    final value = await _promptMoney(context, 'Ingreso mensual neto', current);
    if (value == null) return;
    final repo = ref.read(settingsRepositoryProvider);
    if (value <= 0) {
      await repo.clearManualMonthlyIncome();
    } else {
      await repo.setManualMonthlyIncome(value);
    }
  }

  Future<void> _editBucketPreset(
    BuildContext context,
    WidgetRef ref,
    BucketPreset current,
  ) async {
    final chosen = await showDialog<BucketPreset>(
      context: context,
      builder: (_) => SimpleDialog(
        title: const Text('Modelo de reparto'),
        children: [
          _PresetOption(
            preset: BucketPreset.fiftyThirtyTwenty,
            title: '50/30/20',
            subtitle: '50% necesidades · 30% gustos · 20% ahorro. El clásico.',
            selected: current == BucketPreset.fiftyThirtyTwenty,
          ),
          _PresetOption(
            preset: BucketPreset.seventyTwentyTen,
            title: '70/20/10',
            subtitle:
                '70% necesidades · 20% gustos · 10% ahorro. Mejor si el dinero está ajustado.',
            selected: current == BucketPreset.seventyTwentyTen,
          ),
        ],
      ),
    );
    if (chosen == null || chosen == current) return;
    await ref.read(settingsRepositoryProvider).setBucketPreset(chosen);
  }

  Future<void> _editRate(
    BuildContext context,
    WidgetRef ref, {
    required String key,
    required String label,
    required double? current,
    required bool isRate,
    String rateSuffix = '% E.A.',
  }) async {
    final result = await showDialog<({double value, DateTime from})>(
      context: context,
      builder: (_) => _RateEditorDialog(
        label: label,
        current: current,
        isRate: isRate,
        rateSuffix: rateSuffix,
      ),
    );
    if (result == null) return;
    await ref
        .read(financialParametersRepositoryProvider)
        .setParameter(
          key: key,
          effectiveFrom: result.from,
          value: result.value,
          label: label,
        );
  }

  Future<void> _exportCsv(BuildContext context, WidgetRef ref) => _export(
    context,
    build: () => ref.read(backupServiceProvider).buildTransactionsCsv(),
    filename: 'guaca-movimientos.csv',
    subject: 'Movimientos de Guaca',
  );

  Future<void> _exportJson(BuildContext context, WidgetRef ref) => _export(
    context,
    build: () => ref.read(backupServiceProvider).buildJsonBackup(),
    filename: 'guaca-respaldo.json',
    subject: 'Respaldo de Guaca',
  );

  /// El informe de diagnóstico es LOCAL y solo sale del teléfono por esta vía:
  /// el usuario lo lee/borra/envía a voluntad (mismo principio que el respaldo
  /// JSON — la app no transmite nada sola, coherente con "no recolectamos").
  Future<void> _diagnosticReport(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final log = ref.read(diagnosticLogProvider);
    final count = await log.entryCount();
    if (!context.mounted) return;
    if (count == 0) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('No hay errores registrados. ¡Buena señal!'),
        ),
      );
      return;
    }
    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Informe de diagnóstico'),
        content: Text(
          'La app registró $count ${count == 1 ? 'error técnico' : 'errores técnicos'}. '
          'El informe solo trae el tipo de error y su rastro en el código: '
          'nunca tus montos, cuentas ni movimientos.\n\n'
          'Envíalo al soporte de Guaca para ayudarnos a encontrar el problema.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop('borrar'),
            child: const Text('Borrar'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop('enviar'),
            child: const Text('Enviar'),
          ),
        ],
      ),
    );
    if (!context.mounted) return;
    switch (action) {
      case 'enviar':
        await _export(
          context,
          build: log.read,
          filename: 'guaca-diagnostico.txt',
          subject: 'Informe de diagnóstico de Guaca',
        );
      case 'borrar':
        await log.clear();
        messenger.showSnackBar(
          const SnackBar(content: Text('Informe borrado.')),
        );
      default:
        break;
    }
  }

  /// Enciende/apaga la actualización de tasas. Al encender consulta DE UNA
  /// (retroalimentación inmediata: el usuario ve que funcionó o que no hay
  /// red); después queda el hook diario del arranque.
  Future<void> _toggleRatesAutoUpdate(
    BuildContext context,
    WidgetRef ref,
    bool enable,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    await ref.read(settingsRepositoryProvider).setRatesAutoUpdate(enable);
    if (!enable) return;
    messenger.showSnackBar(
      const SnackBar(content: Text('Consultando la tasa oficial…')),
    );
    final service = ref.read(ratesUpdateServiceProvider);
    final rates = await service.updateNow();
    if (rates != null) {
      await ref
          .read(settingsRepositoryProvider)
          .setLastRatesCheck(DateTime.now());
    }
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          rates != null
              ? 'Usura actualizada: consumo ${formatEa(rates.consumoEa)}'
              : 'No se pudo consultar (¿sin internet?). Se intentará al abrir '
                    'la app.',
        ),
      ),
    );
  }

  /// Activar exige autenticarse UNA vez (así nadie activa un bloqueo que el
  /// dueño no pueda pasar, ni se activa por un toque accidental).
  Future<void> _toggleAppLock(
    BuildContext context,
    WidgetRef ref,
    bool enable,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    if (enable) {
      final ok = await ref.read(appLockServiceProvider).authenticate();
      if (!ok) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('No se pudo verificar. El bloqueo sigue apagado.'),
          ),
        );
        return;
      }
    }
    await ref.read(settingsRepositoryProvider).setAppLock(enable);
  }

  /// Restaurar un respaldo (N19): elegir archivo → VALIDAR → confirmar
  /// (REEMPLAZA todo) → restaurar atómico → re-barrer motores/recordatorios
  /// sobre el mundo nuevo. Si el archivo es inválido o algo falla, los datos
  /// actuales quedan intactos (rollback) y se avisa en español.
  Future<void> _restoreJson(BuildContext context, WidgetRef ref) async {
    final messenger = ScaffoldMessenger.of(context);
    final service = ref.read(backupServiceProvider);
    // Candado: el picker manda la app a segundo plano y el resume dispara los
    // barridos (recurrencias/cuota de manejo); no deben correr mientras un
    // restore esté en curso (review F3). Se libera pase lo que pase.
    BackupService.restoreInFlight = true;
    try {
      final file = await fs.openFile(
        acceptedTypeGroups: const [
          fs.XTypeGroup(label: 'Respaldo de Guaca', extensions: ['json']),
        ],
      );
      if (file == null || !context.mounted) return;
      final content = await file.readAsString();

      // Valida ANTES del diálogo destructivo: nadie debe confirmar un
      // reemplazo que va a fallar; y el diálogo dice qué trae el archivo.
      final data = service.inspectBackup(content);
      final txCount = (data['transactions'] ?? const []).length;
      final accCount = (data['accounts'] ?? const []).length;
      if (!context.mounted) return;

      final ok = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('¿Restaurar este respaldo?'),
          content: Text(
            'El archivo trae $accCount cuentas y $txCount movimientos. '
            'Se REEMPLAZAN todos los datos actuales de Guaca. Esta acción '
            'no se puede deshacer.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Restaurar'),
            ),
          ],
        ),
      );
      if (ok != true || !context.mounted) return;

      // Modal de progreso no descartable: operación grande de una sola vía
      // (bloquea de paso un segundo toque en "Restaurar").
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        useRootNavigator: true,
        builder: (_) => const PopScope(
          canPop: false,
          child: AlertDialog(
            content: Row(
              children: [
                CircularProgressIndicator(),
                SizedBox(width: 16),
                Expanded(child: Text('Restaurando tu respaldo…')),
              ],
            ),
          ),
        ),
      );
      final RestoreSummary summary;
      try {
        summary = await service.restoreJsonBackup(content);
      } finally {
        if (context.mounted) {
          Navigator.of(context, rootNavigator: true).pop();
        }
      }

      // Re-barrido sobre el mundo NUEVO: materializa recurrencias/cuotas del
      // respaldo y reagenda recordatorios (cancelAllPending mata los avisos
      // huérfanos del estado viejo). Accesorio: un fallo aquí no convierte en
      // error un restore que sí quedó (review F3).
      try {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        await ref
            .read(recurringEngineServiceProvider)
            .runDueAutoRegistrations(today: today);
        await ref.read(cardFeeServiceProvider).chargeDueCardFees(today: today);
        await ref
            .read(paymentReminderServiceProvider)
            .refreshSchedule(now: DateTime.now());
      } catch (_) {
        // El restore quedó bien; el barrido se repite en el próximo resume.
      }

      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Respaldo restaurado: ${summary.transactions} '
            'movimientos y ${summary.accounts} cuentas.',
          ),
        ),
      );
    } on RestoreException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (_) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'No se pudo restaurar. El archivo puede estar dañado; '
            'tus datos actuales no se tocaron.',
          ),
        ),
      );
    } finally {
      BackupService.restoreInFlight = false;
    }
  }

  /// Genera el contenido, lo escribe a un archivo temporal y abre el diálogo de
  /// compartir del sistema. Si algo falla (sin espacio, permiso, sin handler de
  /// compartir), avisa con un SnackBar en vez de fallar en silencio (N20): para
  /// una función de "respaldo" el usuario debe saber si NO se generó.
  Future<void> _export(
    BuildContext context, {
    required Future<String> Function() build,
    required String filename,
    required String subject,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final content = await build();
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/$filename');
      await file.writeAsString(content);
      await SharePlus.instance.share(
        ShareParams(files: [XFile(file.path)], subject: subject),
      );
    } catch (e) {
      messenger.showSnackBar(
        const SnackBar(
          content: Text('No se pudo exportar. Inténtalo de nuevo.'),
        ),
      );
    }
  }
}

/// Formatea una fracción (0.004) como porcentaje legible ("0,4%"). Para tasas que
/// NO son E.A. (el 4×1000).
String _formatPct(double fraction) {
  var s = (fraction * 100).toStringAsFixed(2);
  if (s.contains('.')) {
    s = s.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
  }
  return '${s.replaceAll('.', ',')}%';
}

Future<int?> _promptMoney(BuildContext context, String title, int? initial) {
  return showDialog<int>(
    context: context,
    builder: (_) => _MoneyPromptDialog(title: title, initial: initial),
  );
}

/// Diálogo de monto dueño de su controller (lo libera en dispose). Antes el
/// controller se creaba inline y nunca se liberaba (fuga N47).
class _MoneyPromptDialog extends StatefulWidget {
  final String title;
  final int? initial;
  const _MoneyPromptDialog({required this.title, this.initial});

  @override
  State<_MoneyPromptDialog> createState() => _MoneyPromptDialogState();
}

class _MoneyPromptDialogState extends State<_MoneyPromptDialog> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.initial != null ? groupThousands(widget.initial!) : '',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: const InputDecoration(
          prefixText: r'$ ',
          labelText: 'Monto',
        ),
        keyboardType: TextInputType.number,
        inputFormatters: [ThousandsSeparatorInputFormatter()],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.of(context).pop(moneyOrZero(_controller.text)),
          child: const Text('Guardar'),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;
  const _SectionTitle(this.title);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Text(
        title,
        style: theme.textTheme.titleSmall?.copyWith(
          color: theme.colorScheme.primary,
        ),
      ),
    );
  }
}

/// Opción del diálogo de preset 50/30/20: título, descripción y check si es la
/// elegida. Al tocar, cierra el diálogo devolviendo el preset.
class _PresetOption extends StatelessWidget {
  final BucketPreset preset;
  final String title;
  final String subtitle;
  final bool selected;
  const _PresetOption({
    required this.preset,
    required this.title,
    required this.subtitle,
    required this.selected,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SimpleDialogOption(
      onPressed: () => Navigator.of(context).pop(preset),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              selected ? Icons.radio_button_checked : Icons.radio_button_off,
              color: selected
                  ? theme.colorScheme.primary
                  : theme.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: theme.textTheme.titleSmall),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RateTile extends StatelessWidget {
  final String label;
  final String valueText;
  final VoidCallback onTap;
  const _RateTile({
    required this.label,
    required this.valueText,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(label),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(valueText),
          const SizedBox(width: 8),
          const Icon(Icons.edit_outlined, size: 18),
        ],
      ),
      onTap: onTap,
    );
  }
}

/// Diálogo para editar una tasa (%) o la UVT (pesos), con fecha de vigencia.
class _RateEditorDialog extends StatefulWidget {
  final String label;
  final double? current;
  final bool isRate;
  final String rateSuffix;
  const _RateEditorDialog({
    required this.label,
    required this.current,
    required this.isRate,
    this.rateSuffix = '% E.A.',
  });

  @override
  State<_RateEditorDialog> createState() => _RateEditorDialogState();
}

class _RateEditorDialogState extends State<_RateEditorDialog> {
  late final TextEditingController _controller;
  late DateTime _from;
  String? _error;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _from = DateTime(now.year, now.month, 1);
    final c = widget.current;
    _controller = TextEditingController(
      text: c == null
          ? ''
          : widget.isRate
          ? _trim((c * 100).toStringAsFixed(2))
          : groupThousands(c.round()),
    );
  }

  /// Recorta ceros finales y deja el decimal con COMA (es-CO), como el resto de
  /// la app: la fila de arriba muestra "46,3%" y el campo precargaba "46.26"
  /// con punto (auditoría final L32). El parser de _save acepta ambos.
  String _trim(String s) {
    var out = s;
    if (out.contains('.')) {
      out = out.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
    }
    return out.replaceAll('.', ',');
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.label),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            decoration: InputDecoration(
              labelText: 'Valor',
              suffixText: widget.isRate ? widget.rateSuffix : null,
              prefixText: widget.isRate ? null : r'$ ',
              errorText: _error,
            ),
            keyboardType: TextInputType.numberWithOptions(
              decimal: widget.isRate,
            ),
            inputFormatters: widget.isRate
                ? null
                : [ThousandsSeparatorInputFormatter()],
          ),
          const SizedBox(height: 12),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Vigente desde'),
            subtitle: Text(
              '${_from.day.toString().padLeft(2, '0')}/${_from.month.toString().padLeft(2, '0')}/${_from.year}',
            ),
            trailing: const Icon(Icons.calendar_today_outlined),
            onTap: _pickDate,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(onPressed: _save, child: const Text('Guardar')),
      ],
    );
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _from,
      firstDate: DateTime(2020),
      lastDate: DateTime(DateTime.now().year + 5, 12, 31),
    );
    if (picked != null) setState(() => _from = picked);
  }

  void _save() {
    final double? value;
    if (widget.isRate) {
      final raw = _controller.text
          .replaceAll(',', '.')
          .replaceAll(RegExp(r'[^0-9.]'), '');
      final pct = double.tryParse(raw);
      value = pct == null ? null : pct / 100;
    } else {
      value = moneyOrZero(_controller.text).toDouble();
    }
    if (value == null || value <= 0) {
      // Antes se cerraba en silencio como si hubiera guardado y la app seguía
      // con el valor viejo. Ahora avisa y no cierra (hallazgo N49).
      setState(
        () => _error = widget.isRate
            ? 'Escribe una tasa válida mayor que 0'
            : 'Escribe un valor válido mayor que 0',
      );
      return;
    }
    Navigator.of(context).pop((value: value, from: _from));
  }
}
