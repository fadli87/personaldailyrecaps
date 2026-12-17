import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../models/task_models.dart';
import 'local_db.dart';
import 'notification_service.dart';
import 'sync_service.dart';

class TaskService {
  static const String _categoriesPrefsKey = 'custom_task_categories_v1';
  static const String _morningReminderPrefsKey = 'task_morning_reminder_hhmm';

  static const Map<int, String> _weekdayToRrule = <int, String>{
    DateTime.monday: 'MO',
    DateTime.tuesday: 'TU',
    DateTime.wednesday: 'WE',
    DateTime.thursday: 'TH',
    DateTime.friday: 'FR',
    DateTime.saturday: 'SA',
    DateTime.sunday: 'SU',
  };

  /// Menentukan apakah suatu tugas muncul pada tanggal [date] berdasarkan `due_date` dan `repeat_rule`.
  static bool doesTaskOccurOnDate(DailyTask task, DateTime date) {
    if (task.deletedAt != null || task.status == 'cancelled') return false;
    final target = DateTime(date.year, date.month, date.day);
    final start =
        DateTime(task.dueDate.year, task.dueDate.month, task.dueDate.day);
    if (target.isBefore(start)) return false;

    final rule = task.repeatRule?.trim();
    if (rule == null || rule.isEmpty) {
      return target == start;
    }

    if (rule == 'DAILY') return true;

    if (rule.startsWith('WEEKLY')) {
      final match = RegExp(r'BYDAY=([A-Z,]+)').firstMatch(rule);
      if (match == null) {
        return target.weekday == start.weekday;
      }
      final days = match.group(1)!.split(',').toSet();
      final code = _weekdayToRrule[target.weekday];
      return code != null && days.contains(code);
    }

    if (rule.startsWith('MONTHLY')) {
      final match = RegExp(r'BYMONTHDAY=(\d+)').firstMatch(rule);
      final wantedDay =
          match != null ? int.tryParse(match.group(1)!) ?? start.day : start.day;
      final lastDayOfMonth = DateTime(target.year, target.month + 1, 0).day;
      final effectiveDay =
          wantedDay > lastDayOfMonth ? lastDayOfMonth : wantedDay;
      return target.day == effectiveDay;
    }

    return target == start;
  }

  Future<String> getMorningReminderTime() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_morningReminderPrefsKey) ?? '07:00';
    } catch (_) {
      return '07:00';
    }
  }

  Future<void> setMorningReminderTime(String hhmm) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_morningReminderPrefsKey, hhmm);
    await rescheduleNotifications();
  }

  Future<List<String>> getCategories() async {
    final list = List<String>.from(kDefaultTaskCategories);
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_categoriesPrefsKey);
      if (raw != null && raw.isNotEmpty) {
        final decoded = (jsonDecode(raw) as List<dynamic>).cast<String>();
        for (final c in decoded) {
          if (!list.any((e) => e.toLowerCase() == c.toLowerCase())) {
            list.add(c);
          }
        }
      }
    } catch (_) {}
    return list;
  }

  Future<void> addCustomCategory(String name) async {
    final cleaned = name.trim();
    if (cleaned.isEmpty) return;
    final all = await getCategories();
    if (all.any((e) => e.toLowerCase() == cleaned.toLowerCase())) return;
    final prefs = await SharedPreferences.getInstance();
    final custom = <String>[];
    final raw = prefs.getString(_categoriesPrefsKey);
    if (raw != null && raw.isNotEmpty) {
      custom.addAll((jsonDecode(raw) as List<dynamic>).cast<String>());
    }
    custom.add(cleaned);
    await prefs.setString(_categoriesPrefsKey, jsonEncode(custom));
  }

  Future<List<DailyTask>> getAllActiveTasks() async {
    final db = await LocalDb.instance.database;
    final rows = await db.query(
      'tasks',
      where: 'deleted_at IS NULL',
      orderBy: 'priority DESC, due_date ASC, sort_order ASC, created_at ASC',
    );
    return rows.map(DailyTask.fromMap).toList();
  }

  Future<Map<String, List<TaskSubitem>>> _loadSubitemsMap(
    List<String> taskIds,
  ) async {
    if (taskIds.isEmpty) return const {};
    final db = await LocalDb.instance.database;
    final placeholders = List.filled(taskIds.length, '?').join(',');
    final rows = await db.query(
      'task_subitems',
      where: 'task_id IN ($placeholders) AND deleted_at IS NULL',
      whereArgs: taskIds,
      orderBy: 'sort_order ASC, created_at ASC',
    );
    final map = <String, List<TaskSubitem>>{};
    for (final r in rows) {
      final s = TaskSubitem.fromMap(r);
      map.putIfAbsent(s.taskId, () => []).add(s);
    }
    return map;
  }

  Future<Set<String>> _loadCompletedTaskIdsOnDate(DateTime date) async {
    final db = await LocalDb.instance.database;
    final dateStr = DateTime(date.year, date.month, date.day)
        .toIso8601String()
        .split('T')
        .first;
    final rows = await db.query(
      'task_completions',
      columns: ['task_id'],
      where: 'tanggal = ? AND deleted_at IS NULL',
      whereArgs: [dateStr],
    );
    return rows.map((r) => r['task_id'] as String).toSet();
  }

  Future<({List<TaskViewItem> overdue, List<TaskViewItem> todayTasks})>
      getTasksForDate(DateTime date) async {
    final targetDay = DateTime(date.year, date.month, date.day);
    final tasks = await getAllActiveTasks();
    final completedIds = await _loadCompletedTaskIdsOnDate(targetDay);
    final subMap = await _loadSubitemsMap(tasks.map((t) => t.id).toList());

    final overdue = <TaskViewItem>[];
    final todayTasks = <TaskViewItem>[];

    for (final t in tasks) {
      final subs = subMap[t.id] ?? const <TaskSubitem>[];
      final taskDay = DateTime(t.dueDate.year, t.dueDate.month, t.dueDate.day);

      if (!t.isRepeating && taskDay.isBefore(targetDay) && t.status == 'open') {
        overdue.add(TaskViewItem(
          task: t,
          isCompleted: false,
          isOverdue: true,
          subitems: subs,
        ));
        continue;
      }

      if (doesTaskOccurOnDate(t, targetDay)) {
        final isCompleted = t.isRepeating
            ? completedIds.contains(t.id)
            : (t.status == 'done');
        todayTasks.add(TaskViewItem(
          task: t,
          isCompleted: isCompleted,
          isOverdue: false,
          subitems: subs,
        ));
      }
    }

    todayTasks.sort((a, b) {
      if (a.isCompleted != b.isCompleted) return a.isCompleted ? 1 : -1;
      final pCmp = b.task.priority.compareTo(a.task.priority);
      if (pCmp != 0) return pCmp;
      return (a.task.dueTime ?? '99:99').compareTo(b.task.dueTime ?? '99:99');
    });

    return (overdue: overdue, todayTasks: todayTasks);
  }

  Future<({int completed, int total, int overdueCount})> getTodaySummary([
    DateTime? nowOverride,
  ]) async {
    final now = nowOverride ?? DateTime.now();
    final res = await getTasksForDate(now);
    final total = res.todayTasks.length + res.overdue.length;
    final completed = res.todayTasks.where((e) => e.isCompleted).length;
    return (
      completed: completed,
      total: total,
      overdueCount: res.overdue.length,
    );
  }

  Future<Map<DateTime, List<TaskViewItem>>> getTasksForMonth(
    DateTime month,
  ) async {
    final tasks = await getAllActiveTasks();
    if (tasks.isEmpty) return const {};

    final db = await LocalDb.instance.database;
    final firstDay = DateTime(month.year, month.month, 1);
    final lastDay = DateTime(month.year, month.month + 1, 0);
    final startStr = firstDay.toIso8601String().split('T').first;
    final endStr = lastDay.toIso8601String().split('T').first;

    final compRows = await db.query(
      'task_completions',
      where: 'tanggal >= ? AND tanggal <= ? AND deleted_at IS NULL',
      whereArgs: [startStr, endStr],
    );
    final compSet = <String>{
      for (final r in compRows) '${r['task_id']}|${r['tanggal']}',
    };
    final subMap = await _loadSubitemsMap(tasks.map((t) => t.id).toList());

    final map = <DateTime, List<TaskViewItem>>{};
    for (int d = 1; d <= lastDay.day; d++) {
      final day = DateTime(month.year, month.month, d);
      final dayStr = day.toIso8601String().split('T').first;
      final items = <TaskViewItem>[];
      for (final t in tasks) {
        if (doesTaskOccurOnDate(t, day)) {
          final isComp = t.isRepeating
              ? compSet.contains('${t.id}|$dayStr')
              : (t.status == 'done');
          items.add(TaskViewItem(
            task: t,
            isCompleted: isComp,
            subitems: subMap[t.id] ?? const [],
          ));
        }
      }
      if (items.isNotEmpty) {
        map[day] = items;
      }
    }
    return map;
  }

  Future<void> saveTask(
    DailyTask task, {
    List<String>? subitemTitles,
  }) async {
    final db = await LocalDb.instance.database;
    final nowStr = DateTime.now().toIso8601String();
    final data = task.toMap()
      ..['updated_at'] = nowStr
      ..['is_synced'] = 0;

    await db.transaction((txn) async {
      final existing = await txn.query(
        'tasks',
        columns: ['id'],
        where: 'id = ?',
        whereArgs: [task.id],
        limit: 1,
      );
      if (existing.isEmpty) {
        await txn.insert('tasks', data);
      } else {
        await txn.update('tasks', data, where: 'id = ?', whereArgs: [task.id]);
      }

      if (subitemTitles != null) {
        await txn.update(
          'task_subitems',
          {
            'deleted_at': nowStr,
            'updated_at': nowStr,
            'is_synced': 0,
          },
          where: 'task_id = ? AND deleted_at IS NULL',
          whereArgs: [task.id],
        );
        for (int i = 0; i < subitemTitles.length; i++) {
          final title = subitemTitles[i].trim();
          if (title.isEmpty) continue;
          await txn.insert('task_subitems', {
            'id': const Uuid().v4(),
            'task_id': task.id,
            'title': title,
            'done': 0,
            'sort_order': i,
            'created_at': nowStr,
            'updated_at': nowStr,
            'deleted_at': null,
            'is_synced': 0,
          });
        }
      }
    });

    await rescheduleNotifications();
    Future.microtask(() => SyncService.sync());
  }

  Future<void> toggleTaskCompletion(
    DailyTask task,
    DateTime date,
    bool completed,
  ) async {
    final db = await LocalDb.instance.database;
    final nowStr = DateTime.now().toIso8601String();
    final dateStr = DateTime(date.year, date.month, date.day)
        .toIso8601String()
        .split('T')
        .first;

    if (task.isRepeating) {
      final existing = await db.query(
        'task_completions',
        columns: ['id'],
        where: 'task_id = ? AND tanggal = ?',
        whereArgs: [task.id, dateStr],
        limit: 1,
      );
      if (completed) {
        if (existing.isEmpty) {
          await db.insert('task_completions', {
            'id': const Uuid().v4(),
            'task_id': task.id,
            'tanggal': dateStr,
            'completed_at': nowStr,
            'created_at': nowStr,
            'updated_at': nowStr,
            'deleted_at': null,
            'is_synced': 0,
          });
        } else {
          await db.update(
            'task_completions',
            {
              'completed_at': nowStr,
              'updated_at': nowStr,
              'deleted_at': null,
              'is_synced': 0,
            },
            where: 'id = ?',
            whereArgs: [existing.first['id']],
          );
        }
      } else if (existing.isNotEmpty) {
        await db.update(
          'task_completions',
          {
            'deleted_at': nowStr,
            'updated_at': nowStr,
            'is_synced': 0,
          },
          where: 'id = ?',
          whereArgs: [existing.first['id']],
        );
      }
    } else {
      await db.update(
        'tasks',
        {
          'status': completed ? 'done' : 'open',
          'completed_at': completed ? nowStr : null,
          'updated_at': nowStr,
          'is_synced': 0,
        },
        where: 'id = ?',
        whereArgs: [task.id],
      );
    }

    await rescheduleNotifications();
    Future.microtask(() => SyncService.sync());
  }

  Future<void> moveTaskDate(DailyTask task, DateTime newDate) async {
    final db = await LocalDb.instance.database;
    final nowStr = DateTime.now().toIso8601String();
    final dateStr = DateTime(newDate.year, newDate.month, newDate.day)
        .toIso8601String()
        .split('T')
        .first;
    await db.update(
      'tasks',
      {
        'due_date': dateStr,
        'updated_at': nowStr,
        'is_synced': 0,
      },
      where: 'id = ?',
      whereArgs: [task.id],
    );
    await rescheduleNotifications();
    Future.microtask(() => SyncService.sync());
  }

  /// Soft delete tugas tanpa menghapus riwayat `task_completions` (sesuai aturan Tahap 6).
  Future<void> softDeleteTask(String taskId) async {
    final db = await LocalDb.instance.database;
    final nowStr = DateTime.now().toIso8601String();
    await db.update(
      'tasks',
      {
        'deleted_at': nowStr,
        'updated_at': nowStr,
        'is_synced': 0,
      },
      where: 'id = ?',
      whereArgs: [taskId],
    );
    await rescheduleNotifications();
    Future.microtask(() => SyncService.sync());
  }

  Future<void> toggleSubitem(TaskSubitem item, bool done) async {
    final db = await LocalDb.instance.database;
    final nowStr = DateTime.now().toIso8601String();
    await db.update(
      'task_subitems',
      {
        'done': done ? 1 : 0,
        'updated_at': nowStr,
        'is_synced': 0,
      },
      where: 'id = ?',
      whereArgs: [item.id],
    );
    Future.microtask(() => SyncService.sync());
  }

  Future<void> rescheduleNotifications() async {
    final tasks = await getAllActiveTasks();
    final morning = await getMorningReminderTime();
    await NotificationService.rescheduleTasks(
      tasks,
      morningDefaultHHmm: morning,
    );
  }
}
