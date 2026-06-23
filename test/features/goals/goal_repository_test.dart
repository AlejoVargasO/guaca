import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:guaca/core/database/app_database.dart';
import 'package:guaca/features/goals/data/goal_repository.dart';

void main() {
  late AppDatabase db;
  late GoalRepository repo;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
    repo = GoalRepository(db);
  });
  tearDown(() => db.close());

  test('crear, editar (quitar fecha) y borrar una meta', () async {
    final id = await repo.createGoal(
      name: 'Viaje',
      targetAmount: 5000000,
      deadline: DateTime(2026, 12, 1),
    );
    var goals = await repo.watchActiveGoals().first;
    expect(goals.length, 1);
    expect(goals.single.name, 'Viaje');
    expect(goals.single.targetAmount, 5000000);
    expect(goals.single.deadline, DateTime(2026, 12, 1));

    // Editar y QUITAR la fecha (deadline: null la borra, no la deja como estaba).
    await repo.updateGoal(
      id: id,
      name: 'Viaje a la costa',
      targetAmount: 6000000,
      deadline: null,
    );
    goals = await repo.watchActiveGoals().first;
    expect(goals.single.name, 'Viaje a la costa');
    expect(goals.single.targetAmount, 6000000);
    expect(goals.single.deadline, isNull);

    await repo.deleteGoal(id);
    expect(await repo.watchActiveGoals().first, isEmpty);
  });

  test('rechaza nombre vacío o meta <= 0 (N28/defensa de datos)', () async {
    expect(() => repo.createGoal(name: '   ', targetAmount: 1000),
        throwsArgumentError);
    expect(() => repo.createGoal(name: 'X', targetAmount: 0),
        throwsArgumentError);
  });
}
