import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/database_provider.dart';
import 'package:guaca/features/settings/data/backup_service.dart';

final backupServiceProvider = Provider<BackupService>((ref) {
  return BackupService(ref.watch(databaseProvider));
});
