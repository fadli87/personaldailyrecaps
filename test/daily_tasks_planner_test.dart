import 'package:flutter_test/flutter_test.dart';
import 'package:sf_daily_recap/models/account.dart';
import 'package:sf_daily_recap/models/task_models.dart';
import 'package:sf_daily_recap/services/backup_service.dart';
import 'package:sf_daily_recap/services/ledger_schema.dart';
import 'package:sf_daily_recap/services/ledger_service.dart';
import 'package:sf_daily_recap/services/local_db.dart';
import 'package:sf_daily_recap/services/notification_service.dart';
import 'package:sf_daily_recap/services/sync_service.dart';
import 'package:sf_daily_recap/services/task_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late Database db;
  late TaskService taskService;
  late LedgerService ledgerService;

  setUp(() async {
    SyncService.clearColCacheForTesting();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    for (final s in ledgerSchemaStatements) {
      await db.execute(s);
    }
    await db.execute('''
      CREATE TABLE IF NOT EXISTS pending_deletions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        table_name TEXT NOT NULL,
        record_id TEXT NOT NULL
      )
    ''');
    await LocalDb.ensureSchemaForTesting(db);
    LocalDb.setMockDatabase(db);

    taskService = TaskService();
    ledgerService = LedgerService();
  });

  tearDown(() async {
    LocalDb.setMockDatabase(null);
    await db.close();
  });

  test('Tahap 6: tugas harian berulang diselesaikan hari ini tidak menyelesaikan besok & tidak ubah saldo',
      () async {
    final cash = Account.create(
      name: 'Tunai',
      kind: 'cash',
      walletKey: 'cash',
      openingBalance: 250000,
    );
    await ledgerService.saveAccount(cash);

    final dailyTask = DailyTask.create(
      title: 'Cek order WiFi pagi',
      category: 'Sales WiFi',
      dueDate: DateTime(2026, 12, 17),
      repeatRule: 'DAILY',
    );
    await taskService.saveTask(dailyTask, subitemTitles: ['Follow up prospek']);

    // Selesaikan untuk 17 Des
    await taskService.toggleTaskCompletion(
      dailyTask,
      DateTime(2026, 12, 17),
      true,
    );

    final dec17 = await taskService.getTasksForDate(DateTime(2026, 12, 17));
    expect(dec17.todayTasks.length, 1);
    expect(dec17.todayTasks.first.isCompleted, isTrue);
    expect(dec17.todayTasks.first.subitems.length, 1);

    // Besok (18 Des) harus belum selesai
    final dec18 = await taskService.getTasksForDate(DateTime(2026, 12, 18));
    expect(dec18.todayTasks.length, 1);
    expect(dec18.todayTasks.first.isCompleted, isFalse);

    // Saldo dompet tidak berubah
    final balances = await ledgerService.getAccountBalances();
    final cashBal = balances.firstWhere((b) => b.accountId == cash.id).balance;
    expect(cashBal, 250000);
  });

  test('Tahap 6: tugas terlambat muncul di daftar overdue', () async {
    final oldTask = DailyTask.create(
      title: 'Kirim desain banner',
      category: 'Desain',
      dueDate: DateTime(2026, 12, 15),
    );
    await taskService.saveTask(oldTask);

    final dec17 = await taskService.getTasksForDate(DateTime(2026, 12, 17));
    expect(dec17.overdue.length, 1);
    expect(dec17.overdue.first.task.id, oldTask.id);
    expect(dec17.overdue.first.isOverdue, isTrue);
  });

  test('Tahap 6: soft delete tugas berulang mempertahankan riwayat task_completions',
      () async {
    final task = DailyTask.create(
      title: 'Lap rantai motor',
      category: 'Ojol/Kendaraan',
      dueDate: DateTime(2026, 12, 10),
      repeatRule: 'DAILY',
    );
    await taskService.saveTask(task);
    await taskService.toggleTaskCompletion(task, DateTime(2026, 12, 17), true);

    await taskService.softDeleteTask(task.id);

    final active = await taskService.getAllActiveTasks();
    expect(active, isEmpty);

    final taskRows =
        await db.query('tasks', where: 'id = ?', whereArgs: [task.id]);
    expect(taskRows.first['deleted_at'], isNotNull);

    // Riwayat completions tidak ikut terhapus
    final compRows = await db.query(
      'task_completions',
      where: 'task_id = ? AND deleted_at IS NULL',
      whereArgs: [task.id],
    );
    expect(compRows.length, 1);
  });

  test('Tahap 6: pengingat berubah setelah ubah tanggal & syncOrder/backup mencakup tabel tugas',
      () async {
    final task = DailyTask.create(
      title: 'Bayar tagihan internet',
      category: 'Keuangan',
      dueDate: DateTime(2026, 12, 18),
      dueTime: '09:00',
      remindBeforeMin: 30,
    );
    await taskService.saveTask(task);

    final beforeMove = NotificationService.computeReminderDateTime(
      task: task,
      occurrenceDate: task.dueDate,
    );
    expect(beforeMove, DateTime(2026, 12, 18, 8, 30));

    await taskService.moveTaskDate(task, DateTime(2026, 12, 20));
    final updated = (await taskService.getAllActiveTasks()).first;
    final afterMove = NotificationService.computeReminderDateTime(
      task: updated,
      occurrenceDate: updated.dueDate,
    );
    expect(afterMove, DateTime(2026, 12, 20, 8, 30));

    // Backup JSON mencakup 3 tabel baru
    final backup = await BackupService.buildLocalBackupMap(db);
    final counts = backup['counts'] as Map<String, int>;
    expect(counts.containsKey('tasks'), isTrue);
    expect(counts.containsKey('task_completions'), isTrue);
    expect(counts.containsKey('task_subitems'), isTrue);

    // Push task_completions memakai onConflict = 'task_id,tanggal'
    await taskService.toggleTaskCompletion(
      DailyTask.create(
        title: 'Rutin',
        dueDate: DateTime(2026, 12, 17),
        repeatRule: 'DAILY',
      ),
      DateTime(2026, 12, 17),
      true,
    );
    String? receivedOnConflict;
    final failures = await SyncService.pushTableWithAdapter(
      db,
      'task_completions',
      (table, data, onConflict) async {
        receivedOnConflict = onConflict;
      },
    );
    expect(failures, 0);
    expect(receivedOnConflict, 'task_id,tanggal');
  });
}
