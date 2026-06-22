import 'package:guaca/core/database/app_database.dart';

/// Un presupuesto junto con su categoría (puede faltar solo en teoría: la FK la
/// garantiza). Resultado del join del repositorio, análogo a `TransactionView`.
class BudgetView {
  final Budget budget;
  final Category? category;

  const BudgetView({required this.budget, required this.category});
}
