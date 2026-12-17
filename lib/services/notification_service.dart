import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import '../models/task_models.dart';

/// Layanan notifikasi lokal untuk pengingat tugas harian (Tahap 6).
/// Aman dijalankan pada lingkungan headless/unit test (gagal senyap bila plugin tidak tersedia).
class NotificationService {
  static final FlutterLocalNotificationsPlugin _plugin =
      FlutterLocalNotificationsPlugin();
  static bool _initialized = false;

  static Future<void> ensureInitialized() async {
    if (_initialized || kIsWeb) return;
    try {
      tz.initializeTimeZones();
      const androidSettings =
          AndroidInitializationSettings('@mipmap/ic_launcher');
      const initSettings = InitializationSettings(android: androidSettings);
      await _plugin.initialize(initSettings);
      _initialized = true;
    } catch (e) {
      debugPrint('NotificationService init dilewati: $e');
    }
  }

  static Future<bool> requestPermission() async {
    try {
      await ensureInitialized();
      final androidImpl = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      final granted = await androidImpl?.requestNotificationsPermission();
      return granted ?? true;
    } catch (_) {
      return false;
    }
  }

  /// Menghitung waktu pengingat yang dijadwalkan untuk sebuah tugas (dapat diuji secara murni).
  static DateTime? computeReminderDateTime({
    required DailyTask task,
    required DateTime occurrenceDate,
    String morningDefaultHHmm = '07:00',
  }) {
    final timeStr = (task.dueTime != null && task.dueTime!.contains(':'))
        ? task.dueTime!
        : morningDefaultHHmm;
    final parts = timeStr.split(':');
    final hour = int.tryParse(parts[0]) ?? 7;
    final minute = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;

    var dt = DateTime(
      occurrenceDate.year,
      occurrenceDate.month,
      occurrenceDate.day,
      hour,
      minute,
    );
    if (task.dueTime != null && task.remindBeforeMin != null) {
      dt = dt.subtract(Duration(minutes: task.remindBeforeMin!));
    }
    return dt;
  }

  /// Menjadwalkan ulang notifikasi pengingat tugas yang masih aktif untuk 7 hari ke depan.
  static Future<int> rescheduleTasks(
    List<DailyTask> openTasks, {
    String morningDefaultHHmm = '07:00',
    DateTime? nowOverride,
  }) async {
    final now = nowOverride ?? DateTime.now();
    int scheduledCount = 0;

    try {
      await ensureInitialized();
      if (!_initialized) return 0;
      await _plugin.cancelAll();

      const details = NotificationDetails(
        android: AndroidNotificationDetails(
          'sf_daily_tasks',
          'Pengingat Tugas Harian',
          channelDescription: 'Pengingat tugas dan jadwal Rencana SF Daily',
          importance: Importance.high,
          priority: Priority.high,
        ),
      );

      for (final task in openTasks) {
        if (task.deletedAt != null || task.status != 'open') continue;
        final targetDate = task.dueDate.isBefore(
          DateTime(now.year, now.month, now.day),
        )
            ? DateTime(now.year, now.month, now.day)
            : task.dueDate;
        final triggerAt = computeReminderDateTime(
          task: task,
          occurrenceDate: targetDate,
          morningDefaultHHmm: morningDefaultHHmm,
        );
        if (triggerAt == null || !triggerAt.isAfter(now)) continue;

        final notifId = task.id.hashCode & 0x7fffffff;
        await _plugin.zonedSchedule(
          notifId,
          task.title,
          task.category,
          tz.TZDateTime.from(triggerAt, tz.local),
          details,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
          uiLocalNotificationDateInterpretation:
              UILocalNotificationDateInterpretation.absoluteTime,
        );
        scheduledCount++;
      }
    } catch (e) {
      debugPrint('NotificationService reschedule dilewati: $e');
    }
    return scheduledCount;
  }
}
