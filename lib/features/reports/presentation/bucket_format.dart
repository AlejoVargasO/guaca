import 'package:flutter/material.dart';
import 'package:guaca/core/theme/app_colors.dart';
import 'package:guaca/features/reports/domain/bucket_breakdown.dart';

/// Presentación calmada del estado de un cubo 50/30/20: color, ícono y texto.
///
/// A diferencia del semáforo de presupuestos, aquí **no hay rojo**: el principio
/// es informar, no juzgar. "Vas bien" (verde) o "Ojo" (ámbar). Igual que el resto
/// de la app, el color se ajusta al brillo del tema (contraste AA en claro y
/// oscuro) y nunca va solo: lo acompaña el ícono y el texto.
extension BucketLevelX on BucketLevel {
  Color colorFor(Brightness brightness) {
    return switch (this) {
      BucketLevel.onTarget => AppColors.incomeFor(brightness),
      BucketLevel.attention =>
        brightness == Brightness.dark ? AppColors.gold : const Color(0xFFC77800),
    };
  }

  IconData get icon => switch (this) {
        BucketLevel.onTarget => Icons.check_circle_outline,
        BucketLevel.attention => Icons.error_outline,
      };
}
