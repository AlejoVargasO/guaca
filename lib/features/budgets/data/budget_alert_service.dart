import 'package:intl/intl.dart';
import 'package:guaca/core/database/tables/categories_table.dart';
import 'package:guaca/core/money/money.dart';
import 'package:guaca/core/notifications/notification_service.dart';
import 'package:guaca/features/budgets/data/budget_repository.dart';
import 'package:guaca/features/budgets/domain/budget_status.dart';
import 'package:guaca/features/reports/domain/bucket_breakdown.dart';

/// Nivel de aviso según lo gastado vs el tope: 'over', 'danger' o `null` (no
/// molestar por debajo del 85%). Deriva del MISMO `budgetLevelFor` que el
/// semáforo en pantalla, para que ambos coincidan en el borde exacto del 100%
/// (antes la alerta usaba `>=1.0` y el semáforo `>1.0` → veredictos opuestos al
/// gastar justo el tope). Hallazgo N14. Función pura (testeable).
String? budgetAlertLevel(int spent, int limit) {
  if (limit <= 0) return null;
  return switch (budgetLevelFor(spent / limit)) {
    BudgetLevel.over => 'over',
    BudgetLevel.danger => 'danger',
    BudgetLevel.ok || BudgetLevel.warning => null,
  };
}

/// Dispara la notificación "te avisamos cuando te acerques" del presupuesto:
/// tras registrar un gasto, si su categoría cruza el 85% (o el 100%) del tope
/// del mes, lanza un aviso. Cumple la promesa del copy de Presupuesto. Además
/// vigila el agregado del cubo **"gustos"** (Ocio) contra el tope sugerido del
/// preset 50/30/20 (Oleada 2, slice 5) — calmado: sugiere, no regaña.
///
/// Deduplica por (mes, categoría-o-cubo, nivel) en memoria para no repetir el
/// aviso en cada gasto posterior dentro del mismo umbral durante la sesión.
class BudgetAlertService {
  final BudgetRepository _budgets;
  final NotificationService _notifications;
  final Set<String> _sent = {};

  /// ¿El bloqueo de app está activo? Con bloqueo, los avisos NO llevan montos
  /// (solo nivel y porcentaje): la bandeja de notificaciones es legible sin
  /// pasar por el AppLockGate y filtraba gasto/tope exactos — justo el fisgón
  /// casual que el bloqueo dice cubrir (auditoría final L26). Nullable: los
  /// tests y quien no lo cablee conservan el copy completo. En la duda (fallo
  /// de la consulta), se redacta.
  final Future<bool> Function()? isAppLockEnabled;

  BudgetAlertService(this._budgets, this._notifications,
      {this.isAppLockEnabled});

  Future<bool> _redactAmounts() async {
    final check = isAppLockEnabled;
    if (check == null) return false;
    try {
      return await check();
    } catch (_) {
      return true; // en la duda, no filtrar montos
    }
  }

  /// [monthlyIncome]/[preset] alimentan la alerta agregada de gustos (el tope
  /// sugerido = ingreso × recomendación del preset); sin ingreso conocido esa
  /// alerta calla (no hay tope honesto que comparar).
  Future<void> onExpenseRecorded({
    required int? categoryId,
    required DateTime date,
    int? monthlyIncome,
    BucketPreset preset = BucketPreset.fiftyThirtyTwenty,
  }) async {
    if (categoryId == null) return;
    await _checkCategoryBudget(categoryId, date);
    await _checkWantBucket(categoryId, date,
        monthlyIncome: monthlyIncome, preset: preset);
  }

  Future<void> _checkCategoryBudget(int categoryId, DateTime date) async {
    final year = date.year;
    final month = date.month;
    final status = await _budgets.statusFor(categoryId, year, month);
    if (status == null || status.limit <= 0) return;

    final level = budgetAlertLevel(status.spent, status.limit);
    final fraction = status.spent / status.limit;

    // Si el gasto BAJÓ (editar/borrar) y ya no aplica un nivel, limpia sus claves
    // para que volver a cruzarlo re-avise (antes el aviso quedaba silenciado toda
    // la sesión). Hallazgo N15.
    final overKey = '$year-$month-$categoryId-over';
    final dangerKey = '$year-$month-$categoryId-danger';
    if (level == null) {
      _sent..remove(overKey)..remove(dangerKey);
      return;
    }
    if (level == 'danger') {
      _sent.remove(overKey); // si vuelve a pasar del 100%, que re-avise
    }

    final key = '$year-$month-$categoryId-$level';
    if (_sent.contains(key)) return;
    _sent.add(key);

    // Período correcto: si el gasto se fechó en otro mes, no decir "este mes"
    // (hallazgo N41). Porcentaje con floor para no mostrar "100%" en un aviso que
    // NO es de sobregiro (p. ej. 99,5% → 99%). Hallazgo N42.
    final pct = (fraction * 100).floor();
    final period = _periodLabel(year, month);
    final title =
        level == 'over' ? 'Te pasaste del presupuesto' : 'Ojo con tu presupuesto';
    // Con el bloqueo activo, sin cifras en la bandeja (auditoría final L26).
    final String body;
    if (await _redactAmounts()) {
      body = level == 'over'
          ? 'Pasaste tu tope de ${status.name} $period. Toca para ver el detalle.'
          : 'Vas en $pct% de tu tope de ${status.name} $period.';
    } else {
      body = level == 'over'
          ? 'Llevas ${Money(status.spent).format()} en ${status.name} $period, '
              'por encima de tu tope de ${Money(status.limit).format()}.'
          : 'Vas en $pct% de tu tope de ${status.name} '
              '(${Money(status.spent).format()} de ${Money(status.limit).format()}).';
    }

    await _notifications.show(id: _alertId(key), title: title, body: body);
  }

  /// Id de notificación de una alerta: MITAD ALTA del espacio int32 (bit 30
  /// encendido). Los recordatorios programados usan la mitad baja — namespaces
  /// separados: una colisión de hash entre servicios ya no puede reemplazar la
  /// notificación equivocada (diferido del review S1).
  static int _alertId(String key) => 0x40000000 | (key.hashCode & 0x3fffffff);

  /// Alerta agregada del cubo "gustos" (Ocio): si el gasto registrado es de una
  /// categoría want y el TOTAL del cubo en el mes cruza el 85%/100% del tope
  /// sugerido (ingreso × recomendación del preset), avisa una vez por
  /// (mes, nivel). Mismos umbrales y mecánica de dedup/limpieza que el
  /// presupuesto por categoría; copy calmado, sin culpa.
  Future<void> _checkWantBucket(
    int categoryId,
    DateTime date, {
    required int? monthlyIncome,
    required BucketPreset preset,
  }) async {
    if (monthlyIncome == null || monthlyIncome <= 0) return;
    // Solo un gasto de una categoría "gustos" puede mover el total del cubo
    // (también al editar/borrar: el llamador re-invoca con la categoría vieja,
    // y si era want, aquí se limpia el dedup cuando el total baja).
    final bucket = await _budgets.categoryBucket(categoryId);
    if (bucket != CategoryBucket.want) return;

    final year = date.year;
    final month = date.month;
    final spent =
        await _budgets.bucketSpentFor(CategoryBucket.want, year, month);
    // Denominador con la MISMA regla que la BucketsCard (bucketReportProvider):
    // mes en curso → ingreso estable; mes pasado → el ingreso REAL de ese mes
    // (respaldo al estable si fue 0). Sin esto, la notificación de un gasto
    // backdatado podía contradecir la pantalla de ese mes (review).
    final now = DateTime.now();
    var incomeBase = monthlyIncome;
    if (year != now.year || month != now.month) {
      final realized = await _budgets.incomeFor(year, month);
      if (realized > 0) incomeBase = realized;
    }
    final cap =
        (incomeBase * preset.recommendedFor(CategoryBucket.want)).round();
    final level = budgetAlertLevel(spent, cap);

    final overKey = '$year-$month-want-over';
    final dangerKey = '$year-$month-want-danger';
    if (level == null) {
      _sent..remove(overKey)..remove(dangerKey);
      return;
    }
    if (level == 'danger') {
      _sent.remove(overKey);
    }

    final key = '$year-$month-want-$level';
    if (_sent.contains(key)) return;
    _sent.add(key);

    final pct = (spent / cap * 100).floor();
    final period = _periodLabel(year, month);
    final title = level == 'over'
        ? 'Tus gustos pasaron el tope sugerido'
        : 'Un vistazo a tus gustos';
    // Con el bloqueo activo, sin cifras en la bandeja (auditoría final L26).
    final String body;
    if (await _redactAmounts()) {
      body = level == 'over'
          ? 'Tus gustos pasaron el tope sugerido $period (${preset.label}). '
              'Sin culpa: mira si algo puede esperar.'
          : 'Vas en $pct% del tope sugerido de gustos $period.';
    } else {
      body = level == 'over'
          ? 'Llevas ${Money(spent).format()} en gustos $period, sobre el tope '
              'sugerido de ${Money(cap).format()} (${preset.label}). Sin culpa: '
              'mira si algo puede esperar.'
          : 'Vas en $pct% del tope sugerido de gustos $period '
              '(${Money(spent).format()} de ${Money(cap).format()}).';
    }

    await _notifications.show(id: _alertId(key), title: title, body: body);
  }

  /// "este mes" o el nombre del mes si el gasto se fechó en otro (hallazgo N41).
  String _periodLabel(int year, int month) {
    final now = DateTime.now();
    return (year == now.year && month == now.month)
        ? 'este mes'
        : 'en ${DateFormat.MMMM('es').format(DateTime(year, month))}';
  }
}
