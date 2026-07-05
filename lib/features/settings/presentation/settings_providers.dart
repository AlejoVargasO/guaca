import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/database_provider.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart';
import 'package:guaca/features/settings/data/backup_service.dart';
import 'package:guaca/features/settings/data/rates_update_service.dart';

final backupServiceProvider = Provider<BackupService>((ref) {
  return BackupService(ref.watch(databaseProvider));
});

/// Actualización opcional de tasas por internet (usura desde datos.gov.co).
final ratesUpdateServiceProvider = Provider<RatesUpdateService>((ref) {
  return RatesUpdateService(
    ref.watch(financialParametersRepositoryProvider),
    ref.watch(settingsRepositoryProvider),
  );
});

/// Opt-in de la actualización automática de tasas (default: apagado).
final ratesAutoUpdateProvider = StreamProvider<bool>((ref) {
  return ref.watch(settingsRepositoryProvider).watchRatesAutoUpdate();
});
