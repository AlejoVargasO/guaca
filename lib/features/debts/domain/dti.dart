import 'package:guaca/core/money/money.dart';

/// Nivel del semáforo del DTI (relación cuota/ingreso). Umbrales del informe
/// §3/§11: sano < 30%, atención 30–40%, alto > 40% del ingreso neto mensual.
enum DtiLevel { healthy, caution, high }

/// Deriva el nivel a partir de la fracción [ratio] (0..∞). Única fuente de los
/// umbrales 30/40 para que no se desincronicen entre vistas.
DtiLevel dtiLevelFor(double ratio) => switch (ratio) {
  _ when ratio > 0.40 => DtiLevel.high,
  _ when ratio >= 0.30 => DtiLevel.caution,
  _ => DtiLevel.healthy,
};

/// Estado del DTI: cuánto del ingreso mensual se va en obligaciones de deuda.
///
/// `monthlyDebtPayments` = suma de las obligaciones mensuales de cada deuda que
/// el usuario DEBE (cuota del préstamo, mínimo de la tarjeta, interés del gota a
/// gota; el fiado/familiar sin interés aporta 0). Solo se construye con un
/// ingreso > 0; si no se conoce el ingreso, no hay DTI (la UI invita a fijarlo).
class DtiStatus {
  final Money monthlyDebtPayments;
  final Money monthlyIncome;

  /// `true` si el ingreso fue puesto a mano por el usuario (no derivado de los
  /// movimientos). Solo para el texto de la UI.
  final bool incomeIsManual;

  const DtiStatus({
    required this.monthlyDebtPayments,
    required this.monthlyIncome,
    required this.incomeIsManual,
  });

  /// Fracción del ingreso comprometida en deuda. El ingreso siempre es > 0 aquí
  /// (invariante del constructor de fábrica), pero el guard evita dividir por 0.
  double get ratio => monthlyIncome.pesos <= 0
      ? 0
      : monthlyDebtPayments.pesos / monthlyIncome.pesos;

  /// El porcentaje ENTERO que se muestra ("30%"). El nivel se deriva de este
  /// mismo número (no del ratio crudo) para que el % y la etiqueta nunca se
  /// contradigan en los bordes (un 0,299 redondea a 30% y se etiqueta como 30%).
  int get displayPercent => (ratio * 100).round();

  /// Para la barra: nunca pasa de 1 (el exceso se comunica con el nivel/texto).
  double get progress => ratio.clamp(0.0, 1.0);

  DtiLevel get level => dtiLevelFor(displayPercent / 100);
}
