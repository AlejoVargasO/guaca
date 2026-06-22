import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Envoltorio fino sobre flutter_local_notifications: inicializa el plugin, pide
/// el permiso (Android 13+) y muestra avisos. Lo usa el aviso de presupuesto.
class NotificationService {
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  static const _channelId = 'budget_alerts';
  static const _channelName = 'Alertas de presupuesto';
  static const _channelDescription =
      'Avisos cuando te acercas o superas el tope de una categoría.';

  Future<void> init() async {
    if (_initialized) return;
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwin = DarwinInitializationSettings();
    const settings = InitializationSettings(
      android: android,
      iOS: darwin,
      macOS: darwin,
    );
    await _plugin.initialize(settings: settings);
    _initialized = true;
  }

  /// Pide el permiso de notificaciones en Android 13+ (no-op en versiones
  /// anteriores). En iOS lo pide la inicialización Darwin.
  Future<void> requestPermission() async {
    await init();
    await _plugin
        .resolvePlatformSpecificImplementation<
            AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
  }

  Future<void> show({
    required int id,
    required String title,
    required String body,
  }) async {
    await init();
    const android = AndroidNotificationDetails(
      _channelId,
      _channelName,
      channelDescription: _channelDescription,
      importance: Importance.high,
      priority: Priority.high,
    );
    const details = NotificationDetails(
      android: android,
      iOS: DarwinNotificationDetails(),
    );
    await _plugin.show(
      id: id,
      title: title,
      body: body,
      notificationDetails: details,
    );
  }
}
