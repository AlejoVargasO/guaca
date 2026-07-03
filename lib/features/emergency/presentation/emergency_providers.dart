import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';
import 'package:guaca/features/debts/presentation/debt_providers.dart'
    show settingsRepositoryProvider;
import 'package:guaca/features/emergency/domain/emergency_fund.dart';
import 'package:guaca/features/reports/domain/bucket_breakdown.dart';
import 'package:guaca/features/settings/data/settings_repository.dart';
import 'package:guaca/features/transactions/presentation/transaction_providers.dart';

/// Meses de cobertura del fondo elegidos por el usuario (default 6).
final emergencyMonthsProvider = StreamProvider<int>((ref) {
  return ref.watch(settingsRepositoryProvider).watchEmergencyMonths();
});

/// Cuenta de ahorro ligada al fondo (null = sumar todas las de ahorro).
final emergencyAccountIdProvider = StreamProvider<int?>((ref) {
  return ref.watch(settingsRepositoryProvider).watchEmergencyAccountId();
});

/// Lo ya ahorrado para el fondo: el saldo de la cuenta ligada, o —si no hay una
/// ligada (o ya no existe)— la suma de todas las cuentas de ahorro.
final emergencySavedProvider = Provider<int>((ref) {
  final linkedId = ref.watch(emergencyAccountIdProvider).value;
  final accounts = ref.watch(accountsProvider).value ?? const <Account>[];
  if (linkedId != null) {
    for (final a in accounts) {
      // Mismo criterio que la pantalla: solo vale si sigue siendo de ahorro
      // activa. Si fue archivada/borrada o le cambiaron el tipo, caemos al total.
      if (a.id == linkedId && a.type == AccountType.ahorro) return a.balance;
    }
  }
  return accounts
      .where((a) => a.type == AccountType.ahorro)
      .fold<int>(0, (sum, a) => sum + a.balance);
});

/// Fondo de emergencia autocalculado: promedio de gastos esenciales (cubo
/// "necesidad") de los últimos 3 meses × los meses de cobertura, contra lo
/// ahorrado. Reusa los streams por mes (cero queries nuevas).
final emergencyFundProvider = Provider<EmergencyFund>((ref) {
  final months =
      ref.watch(emergencyMonthsProvider).value ??
      SettingsRepository.emergencyMonthsDefault;
  final now = DateTime.now();
  final anchor = DateTime(now.year, now.month);
  // Los DOS meses pasados promedian; el mes en curso (incompleto: los gastos
  // gotean) solo sirve de estimación provisional si no hay historial —
  // incluirlo diluía la meta cada inicio de mes (auditoría final L20).
  final window = [
    DateTime(anchor.year, anchor.month - 2),
    DateTime(anchor.year, anchor.month - 1),
  ];
  final needs = [
    for (final m in window)
      needExpenseTotal(
          ref.watch(monthTransactionsProvider(m)).value ?? const []),
  ];
  final currentNeed = needExpenseTotal(
      ref.watch(monthTransactionsProvider(anchor)).value ?? const []);
  final avg = averageMonthlyNeed(needs, currentMonth: currentNeed);
  return EmergencyFund(
    monthlyNeed: avg ?? 0,
    months: months,
    currentSaved: ref.watch(emergencySavedProvider),
    hasNeedData: avg != null,
  );
});
