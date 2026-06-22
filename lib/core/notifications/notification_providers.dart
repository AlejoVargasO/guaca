import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:guaca/core/notifications/notification_service.dart';

/// Servicio de notificaciones locales (singleton de la app).
final notificationServiceProvider = Provider<NotificationService>((ref) {
  return NotificationService();
});
