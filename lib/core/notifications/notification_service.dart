import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

/// Envoltorio fino sobre flutter_local_notifications: inicializa el plugin, pide
/// el permiso (Android 13+), muestra avisos inmediatos (presupuesto) y **agenda**
/// recordatorios por fecha (pagos de tarjeta y recurrencias).
class NotificationService {
  final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  bool _initialized = false;

  // Canal de avisos de presupuesto (inmediatos).
  static const _budgetChannelId = 'budget_alerts';
  static const _budgetChannelName = 'Alertas de presupuesto';
  static const _budgetChannelDescription =
      'Avisos cuando te acercas o superas el tope de una categoría o el tope '
      'sugerido de tus gustos.';

  // Canal de recordatorios de pago (programados). Separado para que el usuario
  // pueda silenciar/ajustar uno sin afectar el otro (los ajustes de notificación
  // de Android son por canal).
  static const _reminderChannelId = 'payment_reminders';
  static const _reminderChannelName = 'Recordatorios de pago';
  static const _reminderChannelDescription =
      'Te avisamos del corte y la fecha límite de tus tarjetas, y de tus pagos '
      'recurrentes.';

  /// Hook opcional para el toque de un recordatorio (payload = id de la regla o
  /// del crédito). Hoy el toque solo abre la app; este gancho deja listo el
  /// camino para, más adelante, navegar a la regla y confirmar el pago.
  static void Function(String? payload)? onReminderTap;

  Future<void> init() async {
    if (_initialized) return;
    const android = AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwin = DarwinInitializationSettings();
    const settings = InitializationSettings(
      android: android,
      iOS: darwin,
      macOS: darwin,
    );
    await _plugin.initialize(
      settings: settings,
      onDidReceiveNotificationResponse: (response) =>
          onReminderTap?.call(response.payload),
    );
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

  /// Aviso inmediato (lo usa el aviso de presupuesto).
  Future<void> show({
    required int id,
    required String title,
    required String body,
  }) async {
    await init();
    const android = AndroidNotificationDetails(
      _budgetChannelId,
      _budgetChannelName,
      channelDescription: _budgetChannelDescription,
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

  /// Agenda un recordatorio para [scheduledDate] (hora local). Reagendar con el
  /// mismo [id] REEMPLAZA el anterior, así que llamar esto en cada apertura es
  /// idempotente (no acumula duplicados). Usa alarma **inexacta** para no exigir
  /// el permiso de alarma exacta de Android 12+ (un recordatorio de pago tolera
  /// unos minutos de holgura). [scheduledDate] debe ser futura.
  Future<void> scheduleReminder({
    required int id,
    required String title,
    required String body,
    required DateTime scheduledDate,
    String? payload,
  }) async {
    await init();
    final tzDate = tz.TZDateTime.from(scheduledDate, tz.local);
    const android = AndroidNotificationDetails(
      _reminderChannelId,
      _reminderChannelName,
      channelDescription: _reminderChannelDescription,
      importance: Importance.high,
      priority: Priority.high,
    );
    const details = NotificationDetails(
      android: android,
      iOS: DarwinNotificationDetails(),
    );
    await _plugin.zonedSchedule(
      id: id,
      title: title,
      body: body,
      scheduledDate: tzDate,
      notificationDetails: details,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      payload: payload,
    );
  }

  /// Cancela un recordatorio agendado por su id.
  Future<void> cancel(int id) async {
    await init();
    await _plugin.cancel(id: id);
  }

  /// Cancela los recordatorios **agendados** (pendientes), SIN tocar los avisos
  /// ya entregados/en bandeja. Se usa para reagendar desde cero en cada apertura,
  /// así una regla borrada/desactivada no deja un aviso huérfano.
  ///
  /// Importante: NO usar `cancelAll()` del plugin aquí — ese también borra las
  /// notificaciones **ya presentadas** (un recordatorio que ya sonó y sigue en la
  /// bandeja, o una alerta de presupuesto sin leer), que no debemos tocar.
  Future<void> cancelAllPending() async {
    await init();
    await _plugin.cancelAllPendingNotifications();
  }
}
