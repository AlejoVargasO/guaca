import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/core/database/database_provider.dart';
import 'package:guaca/core/database/tables/accounts_table.dart';
import 'package:guaca/features/accounts/presentation/account_providers.dart';
import 'package:guaca/features/goals/data/goal_repository.dart';
import 'package:guaca/features/goals/domain/goal_progress.dart';

final goalRepositoryProvider = Provider<GoalRepository>((ref) {
  return GoalRepository(ref.watch(databaseProvider));
});

/// Metas activas del usuario.
final goalsProvider = StreamProvider<List<Goal>>((ref) {
  return ref.watch(goalRepositoryProvider).watchActiveGoals();
});

/// Metas con su avance: el saldo de la cuenta de ahorro ligada (0 si no hay
/// cuenta ligada, o si la ligada ya no es una cuenta de ahorro activa), y el
/// horizonte para sugerir el aporte (fecha límite o 12 meses).
final goalsWithProgressProvider = Provider<List<GoalProgress>>((ref) {
  final goals = ref.watch(goalsProvider).value ?? const <Goal>[];
  final accounts = ref.watch(accountsProvider).value ?? const <Account>[];
  final now = DateTime.now();

  int savedFor(int? accountId) {
    if (accountId == null) return 0;
    for (final a in accounts) {
      // Solo cuenta si la ligada sigue siendo de ahorro activa (mismo criterio
      // que el fondo de emergencia, para no leer una cuenta que ya no aplica).
      if (a.id == accountId && a.type == AccountType.ahorro) return a.balance;
    }
    return 0;
  }

  return [
    for (final g in goals)
      GoalProgress(
        goal: g,
        saved: savedFor(g.accountId),
        horizonMonths: goalHorizonMonths(g, now),
      ),
  ];
});
