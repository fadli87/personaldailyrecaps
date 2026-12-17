import 'package:uuid/uuid.dart';

const List<String> kDefaultTaskCategories = <String>[
  'Desain',
  'Sales WiFi',
  'Ojol/Kendaraan',
  'Keuangan',
  'Pribadi',
];

class DailyTask {
  final String id;
  final String title;
  final String? notes;
  final String category;
  final int priority; // 0 = rendah, 1 = normal, 2 = tinggi
  final DateTime dueDate;
  final String? dueTime; // 'HH:mm'
  final String? repeatRule; // DAILY | WEEKLY;BYDAY=MO,TU | MONTHLY;BYMONTHDAY=5
  final int? remindBeforeMin;
  final String status; // open | done | cancelled
  final DateTime? completedAt;
  final String? linkedType; // debt | service_item | investment
  final String? linkedId;
  final int sortOrder;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final int isSynced;

  const DailyTask({
    required this.id,
    required this.title,
    this.notes,
    this.category = 'Pribadi',
    this.priority = 1,
    required this.dueDate,
    this.dueTime,
    this.repeatRule,
    this.remindBeforeMin,
    this.status = 'open',
    this.completedAt,
    this.linkedType,
    this.linkedId,
    this.sortOrder = 0,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.isSynced = 0,
  });

  bool get isRepeating => repeatRule != null && repeatRule!.trim().isNotEmpty;

  String get priorityLabel {
    switch (priority) {
      case 0:
        return 'Rendah';
      case 2:
        return 'Tinggi';
      default:
        return 'Normal';
    }
  }

  factory DailyTask.fromMap(Map<String, dynamic> map) {
    int i(dynamic v, [int def = 0]) => (v as num?)?.toInt() ?? def;
    return DailyTask(
      id: map['id'] as String,
      title: map['title'] as String,
      notes: map['notes'] as String?,
      category: (map['category'] as String?) ?? 'Pribadi',
      priority: i(map['priority'], 1),
      dueDate: DateTime.parse(map['due_date'] as String),
      dueTime: map['due_time'] as String?,
      repeatRule: map['repeat_rule'] as String?,
      remindBeforeMin: (map['remind_before_min'] as num?)?.toInt(),
      status: (map['status'] as String?) ?? 'open',
      completedAt: map['completed_at'] != null
          ? DateTime.parse(map['completed_at'] as String)
          : null,
      linkedType: map['linked_type'] as String?,
      linkedId: map['linked_id'] as String?,
      sortOrder: i(map['sort_order']),
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      deletedAt: map['deleted_at'] != null
          ? DateTime.parse(map['deleted_at'] as String)
          : null,
      isSynced: i(map['is_synced']),
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'notes': notes,
        'category': category,
        'priority': priority,
        'due_date': DateTime(dueDate.year, dueDate.month, dueDate.day)
            .toIso8601String()
            .split('T')
            .first,
        'due_time': dueTime,
        'repeat_rule': repeatRule,
        'remind_before_min': remindBeforeMin,
        'status': status,
        'completed_at': completedAt?.toIso8601String(),
        'linked_type': linkedType,
        'linked_id': linkedId,
        'sort_order': sortOrder,
        'created_at': createdAt.toIso8601String(),
        'updated_at': updatedAt.toIso8601String(),
        'deleted_at': deletedAt?.toIso8601String(),
        'is_synced': isSynced,
      };

  factory DailyTask.create({
    required String title,
    String? notes,
    String category = 'Pribadi',
    int priority = 1,
    required DateTime dueDate,
    String? dueTime,
    String? repeatRule,
    int? remindBeforeMin,
    String? linkedType,
    String? linkedId,
    int sortOrder = 0,
  }) {
    final now = DateTime.now();
    return DailyTask(
      id: const Uuid().v4(),
      title: title.trim(),
      notes: notes?.trim().isEmpty == true ? null : notes?.trim(),
      category: category,
      priority: priority,
      dueDate: DateTime(dueDate.year, dueDate.month, dueDate.day),
      dueTime: dueTime,
      repeatRule: repeatRule,
      remindBeforeMin: remindBeforeMin,
      status: 'open',
      linkedType: linkedType,
      linkedId: linkedId,
      sortOrder: sortOrder,
      createdAt: now,
      updatedAt: now,
    );
  }

  DailyTask copyWith({
    String? id,
    String? title,
    String? notes,
    String? category,
    int? priority,
    DateTime? dueDate,
    String? dueTime,
    bool clearDueTime = false,
    String? repeatRule,
    bool clearRepeatRule = false,
    int? remindBeforeMin,
    String? status,
    DateTime? completedAt,
    String? linkedType,
    String? linkedId,
    int? sortOrder,
    DateTime? createdAt,
    DateTime? updatedAt,
    DateTime? deletedAt,
    int? isSynced,
  }) {
    return DailyTask(
      id: id ?? this.id,
      title: title ?? this.title,
      notes: notes ?? this.notes,
      category: category ?? this.category,
      priority: priority ?? this.priority,
      dueDate: dueDate ?? this.dueDate,
      dueTime: clearDueTime ? null : (dueTime ?? this.dueTime),
      repeatRule: clearRepeatRule ? null : (repeatRule ?? this.repeatRule),
      remindBeforeMin: remindBeforeMin ?? this.remindBeforeMin,
      status: status ?? this.status,
      completedAt: completedAt ?? this.completedAt,
      linkedType: linkedType ?? this.linkedType,
      linkedId: linkedId ?? this.linkedId,
      sortOrder: sortOrder ?? this.sortOrder,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
      isSynced: isSynced ?? this.isSynced,
    );
  }
}

class TaskCompletion {
  final String id;
  final String taskId;
  final DateTime tanggal;
  final DateTime completedAt;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final int isSynced;

  const TaskCompletion({
    required this.id,
    required this.taskId,
    required this.tanggal,
    required this.completedAt,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.isSynced = 0,
  });

  factory TaskCompletion.fromMap(Map<String, dynamic> map) {
    return TaskCompletion(
      id: map['id'] as String,
      taskId: map['task_id'] as String,
      tanggal: DateTime.parse(map['tanggal'] as String),
      completedAt: DateTime.parse(map['completed_at'] as String),
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      deletedAt: map['deleted_at'] != null
          ? DateTime.parse(map['deleted_at'] as String)
          : null,
      isSynced: (map['is_synced'] as num?)?.toInt() ?? 0,
    );
  }
}

class TaskSubitem {
  final String id;
  final String taskId;
  final String title;
  final bool done;
  final int sortOrder;
  final DateTime createdAt;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final int isSynced;

  const TaskSubitem({
    required this.id,
    required this.taskId,
    required this.title,
    this.done = false,
    this.sortOrder = 0,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
    this.isSynced = 0,
  });

  factory TaskSubitem.fromMap(Map<String, dynamic> map) {
    return TaskSubitem(
      id: map['id'] as String,
      taskId: map['task_id'] as String,
      title: map['title'] as String,
      done: map['done'] == 1 || map['done'] == true,
      sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
      createdAt: DateTime.parse(map['created_at'] as String),
      updatedAt: DateTime.parse(map['updated_at'] as String),
      deletedAt: map['deleted_at'] != null
          ? DateTime.parse(map['deleted_at'] as String)
          : null,
      isSynced: (map['is_synced'] as num?)?.toInt() ?? 0,
    );
  }

  factory TaskSubitem.create({
    required String taskId,
    required String title,
    int sortOrder = 0,
  }) {
    final now = DateTime.now();
    return TaskSubitem(
      id: const Uuid().v4(),
      taskId: taskId,
      title: title.trim(),
      done: false,
      sortOrder: sortOrder,
      createdAt: now,
      updatedAt: now,
    );
  }
}

class TaskViewItem {
  final DailyTask task;
  final bool isCompleted;
  final bool isOverdue;
  final List<TaskSubitem> subitems;

  const TaskViewItem({
    required this.task,
    required this.isCompleted,
    this.isOverdue = false,
    this.subitems = const [],
  });
}
