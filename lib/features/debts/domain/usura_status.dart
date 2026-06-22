/// Relación de una tasa con el **techo de usura** vigente. Lógica pura.
///
/// - ok: la tasa está holgadamente por debajo de la usura.
/// - near: se acerca al techo (≥ 90% de la usura).
/// - over: iguala o supera la usura (ilegal: en formal, alerta fuerte; en gota a
///   gota, lo normal y por eso hay que concientizar del costo).
enum UsuraLevel { ok, near, over }

/// Nivel de usura de una tasa E.A. [ea] frente al techo [usura] (ambos como
/// fracción anual). Si no conocemos la usura (parámetro no sembrado), devolvemos
/// ok para no alarmar con datos incompletos.
UsuraLevel usuraLevelFor(double ea, double? usura) {
  if (usura == null || usura <= 0) return UsuraLevel.ok;
  if (ea >= usura) return UsuraLevel.over;
  if (ea >= 0.9 * usura) return UsuraLevel.near;
  return UsuraLevel.ok;
}
