import 'package:flutter/foundation.dart'
    show ValueNotifier, debugPrint, visibleForTesting;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'local_db.dart';

class SyncFailureItem {
  final String tableName;
  final String recordId;
  final String? errorCode;
  final String errorMessage;
  final int attempts;
  final DateTime? updatedAt;

  const SyncFailureItem({
    required this.tableName,
    required this.recordId,
    this.errorCode,
    required this.errorMessage,
    required this.attempts,
    this.updatedAt,
  });

  factory SyncFailureItem.fromMap(Map<String, dynamic> map) {
    return SyncFailureItem(
      tableName: map['table_name'] as String,
      recordId: map['record_id'] as String,
      errorCode: map['error_code'] as String?,
      errorMessage: map['error_message'] as String,
      attempts: (map['attempts'] as num?)?.toInt() ?? 1,
      updatedAt: map['updated_at'] != null
          ? DateTime.tryParse(map['updated_at'] as String)
          : null,
    );
  }
}

class SyncStatusSummary {
  final Map<String, int> pendingByTable;
  final int totalPending;
  final int pendingDeletions;
  final List<SyncFailureItem> failures;
  final DateTime? lastSuccessAt;

  const SyncStatusSummary({
    required this.pendingByTable,
    required this.totalPending,
    required this.pendingDeletions,
    required this.failures,
    this.lastSuccessAt,
  });

  bool get hasFailures => failures.isNotEmpty;
  bool get hasPending => totalPending > 0 || pendingDeletions > 0;
  bool get isClean => !hasFailures && !hasPending;
}

typedef UpsertRowFn = Future<void> Function(
  String table,
  Map<String, dynamic> data,
  String? onConflict,
);

typedef UpsertBatchFn = Future<void> Function(
  String table,
  List<Map<String, dynamic>> rows,
  String? onConflict,
);

/// Sinkronisasi SQLite <-> Supabase.
/// - Baris lokal `is_synced = 0` tidak ditimpa oleh pull.
/// - Isolasi per baris pada push: 1 baris gagal tidak memblokir baris lain.
/// - Detail error PostgREST (code, message, details, hint) direkam ke tabel lokal `sync_failures`.
/// - Mendukung semua 16 tabel termasuk goals, goal_accounts, debts, debt_entries, asset_valuations.
class SyncService {
  static const String _lastSuccessPrefsKey = 'sync_last_success_at';
  static const String _lastPullPrefix = 'sync_last_pull_';

  /// Hapus cursor pull inkremental agar sync berikutnya menarik ulang semua baris.
  static Future<void> resetPullCursors() async {
    final prefs = await SharedPreferences.getInstance();
    for (final t in syncOrder) {
      await prefs.remove('$_lastPullPrefix$t');
    }
  }

  /// Tarik ulang penuh semua tabel (mengabaikan cursor `last_pull_at`).
  static Future<void> fullRepull() async {
    await resetPullCursors();
    await sync();
  }

  static SupabaseClient? get _client {
    try {
      return Supabase.instance.client;
    } catch (_) {
      return null;
    }
  }

  /// Urutan push/pull: tabel induk dulu (foreign key).
  /// - accounts & vehicles dulu
  /// - transactions sebelum service_records & debt_entries
  /// - goals sebelum goal_accounts
  /// - debts sebelum debt_entries
  static const List<String> syncOrder = <String>[
    'accounts',
    'vehicles',
    'daily_recap',
    'daily_order',
    'petty_cash_item',
    'daily_extra',
    'fuel_fillings',
    'vehicle_logs',
    'service_items',
    'transactions',
    'service_records',
    'asset_valuations',
    'goals',
    'goal_accounts',
    'debts',
    'debt_entries',
    'tasks',
    'task_completions',
    'task_subitems',
  ];

  /// Kunci utama selain 'id'.
  static const Map<String, String> _pk = <String, String>{
    'daily_extra': 'daily_recap_id',
  };

  /// Kolom onConflict khusus untuk tabel yang punya constraint UNIQUE bisnis.
  static const Map<String, String> _onConflict = <String, String>{
    'daily_recap': 'tanggal',
    'daily_extra': 'daily_recap_id',
    'vehicle_logs': 'vehicle_id,tanggal',
    'goal_accounts': 'goal_id,account_id',
    'asset_valuations': 'account_id,date',
    'task_completions': 'task_id,tanggal',
  };

  static Future<void>? _activeSync;

  @visibleForTesting
  static Future<void> singleFlightSync(Future<void> Function() runner) {
    final existing = _activeSync;
    if (existing != null) return existing;
    final future = runner().whenComplete(() {
      _activeSync = null;
    });
    _activeSync = future;
    return future;
  }

  /// Boolean di Supabase, INTEGER 0/1 di SQLite.
  static const Map<String, List<String>> _boolCols = <String, List<String>>{
    'daily_order': <String>['is_fuel_expense'],
    'accounts': <String>['is_active'],
    'vehicles': <String>['is_active'],
    'goals': <String>['show_on_home'],
    'task_subitems': <String>['done'],
  };

  static final Map<String, Set<String>> _colCache = <String, Set<String>>{};

  /// Format detail error sinkronisasi (termasuk code, message, details, hint dari PostgREST).
  static (String?, String) formatSyncError(Object error) {
    if (error is PostgrestException) {
      final parts = <String>[
        if (error.code != null && error.code!.isNotEmpty) 'code=${error.code}',
        'message=${error.message}',
        if (error.details != null && error.details.toString().isNotEmpty)
          'details=${error.details}',
        if (error.hint != null && error.hint!.isNotEmpty) 'hint=${error.hint}',
      ];
      return (error.code, parts.join(' | '));
    }
    return (null, error.toString());
  }

  static final ValueNotifier<String?> syncProgressNotifier =
      ValueNotifier<String?>(null);
  static Map<String, Duration> lastSyncTimings = const {};
  static Duration? lastTotalSyncDuration;

  static Future<void> sync() => singleFlightSync(_runSync);

  static Future<void> _runSync() async {
    final client = _client;
    if (client == null) return;

    final totalSw = Stopwatch()..start();
    final timings = <String, Duration>{};
    final errors = <String>[];

    Future<void> guard(String label, Future<void> Function() fn) async {
      try {
        await fn();
      } catch (e) {
        final formatted = formatSyncError(e);
        debugPrint('Sync $label gagal: ${formatted.$2}');
        errors.add('$label: ${formatted.$2}');
      }
    }

    try {
      // 1. Penghapusan dulu agar data yang dihapus tidak dibuat ulang.
      syncProgressNotifier.value = 'Menghapus antrean hapus...';
      await guard('hapus', _syncDeletions);

      // 2. Push perubahan lokal (terisolasi per baris).
      int rowFailures = 0;
      for (var i = 0; i < syncOrder.length; i++) {
        final t = syncOrder[i];
        syncProgressNotifier.value =
            'Mengirim $t (${i + 1}/${syncOrder.length})';
        final sw = Stopwatch()..start();
        try {
          rowFailures += await _pushTable(t);
        } catch (e) {
          final formatted = formatSyncError(e);
          debugPrint('Sync push $t gagal: ${formatted.$2}');
          errors.add('push $t: ${formatted.$2}');
        } finally {
          sw.stop();
          timings['push $t'] = sw.elapsed;
          debugPrint('[SyncTiming] push $t: ${sw.elapsedMilliseconds} ms');
        }
      }

      // 3. Pull perubahan remote.
      for (var i = 0; i < syncOrder.length; i++) {
        final t = syncOrder[i];
        syncProgressNotifier.value =
            'Menarik $t (${i + 1}/${syncOrder.length})';
        final sw = Stopwatch()..start();
        await guard('pull $t', () => _pullTable(t));
        sw.stop();
        timings['pull $t'] = sw.elapsed;
        debugPrint('[SyncTiming] pull $t: ${sw.elapsedMilliseconds} ms');
      }

      // 4. Cermin dompet bersama dari Personal Finance (PF -> SF Daily),
      // dengan proteksi tidak menimpa opening_balance/opening_date akun terkunci.
      syncProgressNotifier.value = 'Menyelaraskan cermin PF...';
      await guard('mirror pf_accounts', _mirrorPfAccounts);

      // 5. Bersihkan catatan kegagalan basi untuk baris yang sudah sinkron.
      await guard('cleanup sync_failures', () async {
        final db = await LocalDb.instance.database;
        await cleanupStaleSyncFailures(db);
      });

      totalSw.stop();
      lastSyncTimings = Map.unmodifiable(timings);
      lastTotalSyncDuration = totalSw.elapsed;
      debugPrint(
          '[SyncTiming] TOTAL sync: ${totalSw.elapsedMilliseconds} ms');

      if (errors.isEmpty && rowFailures == 0) {
        await _saveLastSuccessTime(DateTime.now());
      }

      if (errors.isNotEmpty || rowFailures > 0) {
        final summaryParts = <String>[];
        if (rowFailures > 0) {
          summaryParts.add('$rowFailures baris ditolak server');
        }
        if (errors.isNotEmpty) {
          summaryParts.add('${errors.length} proses gagal (${errors.first})');
        }
        throw StateError(
            'Sinkronisasi sebagian gagal: ${summaryParts.join(', ')}');
      }
    } finally {
      syncProgressNotifier.value = null;
    }
  }

  static Future<void> _saveLastSuccessTime(DateTime time) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_lastSuccessPrefsKey, time.toIso8601String());
    } catch (_) {}
  }

  static Future<DateTime?> _getLastSuccessTime() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_lastSuccessPrefsKey);
      if (raw == null || raw.isEmpty) return null;
      return DateTime.tryParse(raw);
    } catch (_) {
      return null;
    }
  }

  /// Membaca status sinkronisasi jujur dari SQLite lokal (pending per tabel, kegagalan, waktu sukses terakhir).
  static Future<SyncStatusSummary> getSyncStatus([Database? overrideDb]) async {
    final db = overrideDb ?? await LocalDb.instance.database;
    final pendingByTable = <String, int>{};
    int totalPending = 0;

    for (final t in syncOrder) {
      if (!await _tableExists(db, t)) continue;
      final cols = await _localCols(db, t);
      if (!cols.contains('is_synced')) continue;
      final cnt = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM $t WHERE is_synced = 0'),
          ) ??
          0;
      if (cnt > 0) {
        pendingByTable[t] = cnt;
        totalPending += cnt;
      }
    }

    int pendingDeletions = 0;
    if (await _tableExists(db, 'pending_deletions')) {
      pendingDeletions = Sqflite.firstIntValue(
            await db.rawQuery('SELECT COUNT(*) FROM pending_deletions'),
          ) ??
          0;
    }

    final failures = <SyncFailureItem>[];
    if (await _tableExists(db, 'sync_failures')) {
      final rows = await db.query(
        'sync_failures',
        orderBy: 'updated_at DESC',
      );
      for (final r in rows) {
        failures.add(SyncFailureItem.fromMap(r));
      }
    }

    final lastSuccess = await _getLastSuccessTime();

    return SyncStatusSummary(
      pendingByTable: pendingByTable,
      totalPending: totalPending,
      pendingDeletions: pendingDeletions,
      failures: failures,
      lastSuccessAt: lastSuccess,
    );
  }

  static Future<void> _mirrorPfAccounts() async {
    final client = _client;
    if (client == null) return;
    final db = await LocalDb.instance.database;
    if (!await _tableExists(db, 'accounts')) return;

    try {
      final pfAccounts = await client
          .from('pf_accounts')
          .select()
          .inFilter('type', ['cash', 'bank', 'ewallet'])
          .isFilter('deleted_at', null);

      for (final pa in pfAccounts as List<dynamic>) {
        final id = pa['id'] as String;
        final name = pa['name'] as String;
        final kind = pa['type'] as String; // cash, bank, ewallet
        final sortOrder = (pa['sort_order'] as num?)?.toInt() ?? 0;
        final isArchived = (pa['is_archived'] as bool?) ?? false;
        final openingBalance = (pa['opening_balance'] as num?)?.toInt() ?? 0;

        // Jangan cermin jika akun bernama atau terindikasi Mandiri (tidak dipakai)
        if (name.toLowerCase().contains('mandiri')) continue;

        final existing =
            await db.query('accounts', where: 'id = ?', whereArgs: [id]);
        final isLocked = existing.isNotEmpty &&
            existing.first['opening_locked_at'] != null;
        final hasDifferentOpening = existing.isNotEmpty &&
            ((existing.first['opening_balance'] as num?)?.toInt() ?? 0) !=
                openingBalance;

        if (isLocked || hasDifferentOpening) {
          // Aturan E: jangan menimpa opening_balance akun terkunci atau berbeda nilai.
          continue;
        }

        final nowStr = DateTime.now().toIso8601String();
        final accountData = <String, dynamic>{
          'id': id,
          'name': name,
          'kind': kind,
          'sort_order': sortOrder,
          'is_active': !isArchived,
          'opening_balance': openingBalance,
          'updated_at': nowStr,
        };

        await client.from('accounts').upsert(accountData);

        final localData = <String, dynamic>{
          'id': id,
          'name': name,
          'kind': kind,
          'sort_order': sortOrder,
          'is_active': !isArchived ? 1 : 0,
          'opening_balance': openingBalance,
          'is_synced': 1,
          'created_at': (pa['created_at'] as String?) ?? nowStr,
          'updated_at': nowStr,
        };

        if (existing.isEmpty) {
          await db.insert('accounts', localData);
        } else {
          await db.update('accounts', localData,
              where: 'id = ?', whereArgs: [id]);
        }
      }
    } catch (e) {
      debugPrint('Gagal mirror pf_accounts ke accounts: $e');
    }
  }

  static Future<bool> _tableExists(DatabaseExecutor db, String table) async {
    final res = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
      [table],
    );
    return res.isNotEmpty;
  }

  static Future<void> _syncDeletions() async {
    final client = _client;
    if (client == null) return;
    final db = await LocalDb.instance.database;
    if (!await _tableExists(db, 'pending_deletions')) return;

    final deletions = await db.query('pending_deletions');
    for (final del in deletions) {
      final queueId = del['id'] as int;
      final table = del['table_name'] as String;
      final recordId = del['record_id'] as String;
      final pk = _pk[table] ?? 'id';
      try {
        await client.from(table).delete().eq(pk, recordId);
        await db
            .delete('pending_deletions', where: 'id = ?', whereArgs: [queueId]);
        await _clearSyncFailure(db, table, recordId);
      } catch (e) {
        final formatted = formatSyncError(e);
        debugPrint('Hapus remote gagal ($table/$recordId): ${formatted.$2}');
        await _recordSyncFailure(
            db, table, recordId, formatted.$1, 'DELETE: ${formatted.$2}');
      }
    }
  }

  static Future<Set<String>> _localCols(Database db, String table) async {
    final cached = _colCache[table];
    if (cached != null) return cached;
    final info = await db.rawQuery('PRAGMA table_info($table)');
    final cols = info.map((r) => r['name'] as String).toSet();
    _colCache[table] = cols;
    return cols;
  }

  @visibleForTesting
  static void clearColCacheForTesting() {
    _colCache.clear();
  }

  /// Menandai seluruh data lokal agar diunggah ulang ke Supabase (re-push all).
  static Future<void> markAllForReupload() async {
    final db = await LocalDb.instance.database;
    for (final t in syncOrder) {
      if (await _tableExists(db, t)) {
        final cols = await _localCols(db, t);
        if (cols.contains('is_synced')) {
          await db.update(t, {'is_synced': 0});
        }
      }
    }
  }

  static Future<void> _recordSyncFailure(
    Database db,
    String table,
    String recordId,
    String? errorCode,
    String errorMessage,
  ) async {
    if (!await _tableExists(db, 'sync_failures')) return;
    final nowStr = DateTime.now().toIso8601String();
    final existing = await db.query(
      'sync_failures',
      columns: ['attempts'],
      where: 'table_name = ? AND record_id = ?',
      whereArgs: [table, recordId],
      limit: 1,
    );
    final nextAttempts = existing.isEmpty
        ? 1
        : (((existing.first['attempts'] as num?)?.toInt() ?? 0) + 1);

    await db.insert(
      'sync_failures',
      {
        'table_name': table,
        'record_id': recordId,
        'error_code': errorCode,
        'error_message': errorMessage,
        'attempts': nextAttempts,
        'updated_at': nowStr,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static Future<void> _clearSyncFailure(
    Database db,
    String table,
    String recordId,
  ) async {
    if (!await _tableExists(db, 'sync_failures')) return;
    await db.delete(
      'sync_failures',
      where: 'table_name = ? AND record_id = ?',
      whereArgs: [table, recordId],
    );
  }

  /// Memperbarui id `daily_recap` lokal agar mengikuti id server untuk tanggal yang sama,
  /// sekaligus memperbarui referensi di `daily_order`, `daily_extra`, dan `petty_cash_item`.
  @visibleForTesting
  static Future<void> reconcileDailyRecapId(
    Database db, {
    required String oldId,
    required String newId,
  }) async {
    if (oldId == newId) return;
    await db.transaction((txn) async {
      final oldRows = await txn.query(
        'daily_recap',
        where: 'id = ?',
        whereArgs: [oldId],
        limit: 1,
      );
      if (oldRows.isEmpty) return;

      final existingNew = await txn.query(
        'daily_recap',
        where: 'id = ?',
        whereArgs: [newId],
        limit: 1,
      );

      for (final child in const ['daily_order', 'petty_cash_item', 'daily_extra']) {
        if (await _tableExists(txn, child)) {
          await txn.update(
            child,
            {'daily_recap_id': newId},
            where: 'daily_recap_id = ?',
            whereArgs: [oldId],
          );
        }
      }

      if (existingNew.isEmpty) {
        await txn.update(
          'daily_recap',
          {'id': newId},
          where: 'id = ?',
          whereArgs: [oldId],
        );
      } else {
        await txn.delete('daily_recap', where: 'id = ?', whereArgs: [oldId]);
      }

      if (await _tableExists(txn, 'sync_failures')) {
        await txn.delete(
          'sync_failures',
          where: 'table_name = ? AND record_id = ?',
          whereArgs: ['daily_recap', oldId],
        );
      }
    });
  }

  /// Menghapus entri `sync_failures` basi untuk baris yang sudah `is_synced = 1`
  /// atau tidak lagi ada di lokal (dan bukan pending deletion).
  @visibleForTesting
  static Future<int> cleanupStaleSyncFailures(Database db) async {
    if (!await _tableExists(db, 'sync_failures')) return 0;
    final failures = await db.query('sync_failures');
    if (failures.isEmpty) return 0;

    final hasPending = await _tableExists(db, 'pending_deletions');
    int removed = 0;

    for (final f in failures) {
      final table = f['table_name'] as String;
      final recordId = f['record_id'] as String;

      if (hasPending) {
        final del = await db.query(
          'pending_deletions',
          columns: ['id'],
          where: 'table_name = ? AND record_id = ?',
          whereArgs: [table, recordId],
          limit: 1,
        );
        if (del.isNotEmpty) continue;
      }

      if (!await _tableExists(db, table)) {
        await _clearSyncFailure(db, table, recordId);
        removed++;
        continue;
      }

      final pk = _pk[table] ?? 'id';
      final cols = await _localCols(db, table);
      final local = await db.query(
        table,
        columns: cols.contains('is_synced') ? ['is_synced'] : [pk],
        where: '$pk = ?',
        whereArgs: [recordId],
        limit: 1,
      );

      if (local.isEmpty ||
          (cols.contains('is_synced') && (local.first['is_synced'] as int?) == 1)) {
        await _clearSyncFailure(db, table, recordId);
        removed++;
      }
    }

    return removed;
  }

  /// Mendorong baris `is_synced = 0` untuk satu tabel dalam batch (maks [batchSize] baris).
  /// Jika satu batch gagal, otomatis fallback baris per baris untuk mengisolasi baris bermasalah.
  @visibleForTesting
  static Future<int> pushTableBatchedWithAdapter(
    Database db,
    String table,
    UpsertBatchFn upsertBatchFn,
    UpsertRowFn upsertRowFn, {
    int batchSize = 100,
  }) async {
    if (!await _tableExists(db, table)) return 0;

    final cols = await _localCols(db, table);
    if (!cols.contains('is_synced')) return 0;

    final pk = _pk[table] ?? 'id';
    final onConflict = _onConflict[table];
    final boolCols = _boolCols[table] ?? const <String>[];

    final rows = await db.query(table, where: 'is_synced = 0');
    if (rows.isEmpty) return 0;

    // daily_recap memakai jalur per-baris agar rekonsiliasi ID server tetap presisi.
    if (table == 'daily_recap') {
      return pushTableWithAdapter(db, table, upsertRowFn);
    }

    int failedCount = 0;
    for (var start = 0; start < rows.length; start += batchSize) {
      final end =
          (start + batchSize > rows.length) ? rows.length : start + batchSize;
      final chunk = rows.sublist(start, end);

      final payload = <Map<String, dynamic>>[];
      for (final r in chunk) {
        final data = Map<String, dynamic>.from(r)..remove('is_synced');
        for (final c in boolCols) {
          if (data[c] != null) data[c] = data[c] == 1;
        }
        payload.add(data);
      }

      try {
        await upsertBatchFn(table, payload, onConflict);
        await db.transaction((txn) async {
          final batch = txn.batch();
          for (var i = 0; i < chunk.length; i++) {
            final r = chunk[i];
            final recordId = r[pk].toString();
            final effectivePk = payload[i][pk] ?? r[pk];
            batch.update(
              table,
              {'is_synced': 1},
              where: '$pk = ?',
              whereArgs: [effectivePk],
            );
            if (await _tableExists(txn, 'sync_failures')) {
              batch.delete(
                'sync_failures',
                where: 'table_name = ? AND record_id IN (?, ?)',
                whereArgs: [table, recordId, effectivePk.toString()],
              );
            }
          }
          await batch.commit(noResult: true);
        });
      } catch (_) {
        // Fallback baris per baris untuk mengisolasi baris yang ditolak server.
        for (var i = 0; i < chunk.length; i++) {
          final r = chunk[i];
          final recordId = r[pk].toString();
          final data = payload[i];
          try {
            await upsertRowFn(table, data, onConflict);
            final effectivePk = data[pk] ?? r[pk];
            await db.update(
              table,
              {'is_synced': 1},
              where: '$pk = ?',
              whereArgs: [effectivePk],
            );
            await _clearSyncFailure(db, table, recordId);
            await _clearSyncFailure(db, table, effectivePk.toString());
          } catch (e) {
            failedCount++;
            final formatted = formatSyncError(e);
            debugPrint('Push $table/$recordId gagal: ${formatted.$2}');
            await _recordSyncFailure(
                db, table, recordId, formatted.$1, formatted.$2);
          }
        }
      }
    }

    return failedCount;
  }

  /// Mendorong baris `is_synced = 0` untuk satu tabel dengan isolasi error per baris.
  /// Mengembalikan jumlah baris yang gagal.
  @visibleForTesting
  static Future<int> pushTableWithAdapter(
    Database db,
    String table,
    UpsertRowFn upsertFn,
  ) async {
    if (!await _tableExists(db, table)) return 0;

    final cols = await _localCols(db, table);
    if (!cols.contains('is_synced')) return 0;

    final pk = _pk[table] ?? 'id';
    final onConflict = _onConflict[table];
    final boolCols = _boolCols[table] ?? const <String>[];

    final rows = await db.query(table, where: 'is_synced = 0');
    int failedCount = 0;

    for (final r in rows) {
      final recordId = r[pk].toString();
      final data = Map<String, dynamic>.from(r)..remove('is_synced');
      for (final c in boolCols) {
        if (data[c] != null) data[c] = data[c] == 1;
      }

      try {
        await upsertFn(table, data, onConflict);
        final effectivePk = data[pk] ?? r[pk];
        await db.update(
          table,
          {'is_synced': 1},
          where: '$pk = ?',
          whereArgs: [effectivePk],
        );
        await _clearSyncFailure(db, table, recordId);
        await _clearSyncFailure(db, table, effectivePk.toString());
      } catch (e) {
        failedCount++;
        final formatted = formatSyncError(e);
        debugPrint('Push $table/$recordId gagal: ${formatted.$2}');
        await _recordSyncFailure(
            db, table, recordId, formatted.$1, formatted.$2);
      }
    }

    return failedCount;
  }

  /// Pemulihan FK 23503 untuk tabel anak `daily_recap` (`petty_cash_item`, `daily_order`, `daily_extra`).
  /// - Cabang 1 (induk ada di lokal): cek tanggal di server, rekonsiliasi ID jika berbeda, upsert induk, lalu ulangi anak.
  /// - Cabang 2 (induk tidak ada di lokal maupun server): TIDAK menghapus baris lokal secara diam-diam;
  ///   melempar error dengan pesan jelas agar tercatat di `sync_failures`.
  @visibleForTesting
  static Future<void> handleDailyRecapChildFkViolation({
    required Database db,
    required String table,
    required Map<String, dynamic> data,
    required String? onConflict,
    required Future<String?> Function(String tanggal) findServerRecapIdByDate,
    required Future<String?> Function(String recapId) findServerRecapIdById,
    required UpsertRowFn upsertFn,
  }) async {
    final recapId = data['daily_recap_id'].toString();
    final localRecap = await db.query(
      'daily_recap',
      where: 'id = ?',
      whereArgs: [recapId],
      limit: 1,
    );

    if (localRecap.isNotEmpty) {
      final recapCols = await _localCols(db, 'daily_recap');
      final recapData = Map<String, dynamic>.from(localRecap.first)
        ..remove('is_synced');
      if (recapCols.contains('tanggal') && recapData['tanggal'] != null) {
        final serverId =
            await findServerRecapIdByDate(recapData['tanggal'].toString());
        if (serverId != null && serverId != recapId) {
          await reconcileDailyRecapId(db, oldId: recapId, newId: serverId);
          // Catatan: `reconcileDailyRecapId` sudah mengganti `id` baris `daily_recap` lokal
          // menjadi `serverId`, sehingga `recapData['id']` aman dipakai untuk `db.update` di bawah.
          recapData['id'] = serverId;
          data['daily_recap_id'] = serverId;
        }
      }
      await upsertFn('daily_recap', recapData, 'tanggal');
      await db.update(
        'daily_recap',
        {'is_synced': 1},
        where: 'id = ?',
        whereArgs: [recapData['id']],
      );
      await upsertFn(table, data, onConflict);
      return;
    }

    final serverParentId = await findServerRecapIdById(recapId);
    if (serverParentId == null) {
      throw StateError(
        'Induk rekap (daily_recap_id=$recapId) tidak ditemukan di lokal maupun server',
      );
    }
    await upsertFn(table, data, onConflict);
  }

  /// Menghapus baris yatim di `petty_cash_item`, `daily_order`, `daily_extra` yang `daily_recap_id`-nya
  /// tidak ada di tabel `daily_recap` lokal maupun di server. Hanya dipanggil secara manual setelah backup JSON & konfirmasi.
  /// Melempar error jika offline/belum login atau jika pengecekan server gagal, sehingga tidak pernah menghapus saat server tak terjangkau.
  static Future<int> cleanupOrphanRecapChildren([
    Database? overrideDb,
    Future<bool> Function(String recapId)? serverHasParentFn,
  ]) async {
    final db = overrideDb ?? await LocalDb.instance.database;
    final client = _client;
    if (serverHasParentFn == null && client == null) {
      throw StateError(
        'Tidak terhubung ke server (offline atau belum login); pembersihan dibatalkan.',
      );
    }
    final serverHasParent = serverHasParentFn ??
        (String recapId) async {
          final row = await client!
              .from('daily_recap')
              .select('id')
              .eq('id', recapId)
              .maybeSingle();
          return row != null;
        };

    final candidates = <({String table, String pkCol, String pkVal, String recapId})>[];
    for (final tbl
        in const ['petty_cash_item', 'daily_order', 'daily_extra']) {
      if (!await _tableExists(db, tbl)) continue;
      final pkCol = _pk[tbl] ?? 'id';
      final orphans = await db.rawQuery('''
        SELECT c.$pkCol AS pk_val, c.daily_recap_id AS recap_id
        FROM $tbl c
        LEFT JOIN daily_recap r ON r.id = c.daily_recap_id
        WHERE r.id IS NULL
          AND c.daily_recap_id IS NOT NULL
          AND TRIM(c.daily_recap_id) != ''
      ''');
      for (final row in orphans) {
        candidates.add((
          table: tbl,
          pkCol: pkCol,
          pkVal: row['pk_val'].toString(),
          recapId: row['recap_id'].toString(),
        ));
      }
    }

    if (candidates.isEmpty) return 0;

    // Cek ulang induknya di server (cache per recapId) sebelum menghapus.
    // Jika serverHasParent melempar error jaringan, eksekusi berhenti di sini tanpa menghapus apa pun.
    final serverCache = <String, bool>{};
    final confirmedOrphans =
        <({String table, String pkCol, String pkVal})>[];
    for (final c in candidates) {
      final existsOnServer = serverCache.containsKey(c.recapId)
          ? serverCache[c.recapId]!
          : (serverCache[c.recapId] = await serverHasParent(c.recapId));
      if (!existsOnServer) {
        confirmedOrphans.add((table: c.table, pkCol: c.pkCol, pkVal: c.pkVal));
      }
    }

    if (confirmedOrphans.isEmpty) return 0;

    int deletedCount = 0;
    await db.transaction((txn) async {
      for (final item in confirmedOrphans) {
        await txn.delete(
          item.table,
          where: '${item.pkCol} = ?',
          whereArgs: [item.pkVal],
        );
        if (await _tableExists(txn, 'sync_failures')) {
          await txn.delete(
            'sync_failures',
            where: 'table_name = ? AND record_id = ?',
            whereArgs: [item.table, item.pkVal],
          );
        }
        deletedCount++;
      }
    });

    return deletedCount;
  }

  static Future<int> _pushTable(String table) async {
    final client = _client;
    if (client == null) return 0;
    final db = await LocalDb.instance.database;

    Future<void> upsertSingle(
      String tbl,
      Map<String, dynamic> data,
      String? onConflict,
    ) async {
      // Tahap 0.7: untuk daily_recap, jika server sudah punya baris untuk tanggal
      // tersebut dengan id berbeda, pakai id server agar tidak bentrok FK/23505.
      if (tbl == 'daily_recap' && data['tanggal'] != null && data['id'] != null) {
        final serverRow = await client
            .from('daily_recap')
            .select('id')
            .eq('tanggal', data['tanggal'])
            .maybeSingle();
        if (serverRow != null) {
          final serverId = serverRow['id'].toString();
          final localId = data['id'].toString();
          if (serverId != localId) {
            await reconcileDailyRecapId(db, oldId: localId, newId: serverId);
            data['id'] = serverId;
          }
        }
      }

      // user_id tidak ada di SQLite: server mengisinya lewat default auth.uid().
      try {
        if (onConflict != null) {
          await client.from(tbl).upsert(data, onConflict: onConflict);
        } else {
          await client.from(tbl).upsert(data);
        }
      } on PostgrestException catch (e) {
        if (e.code == '23503' &&
            (tbl == 'petty_cash_item' ||
                tbl == 'daily_order' ||
                tbl == 'daily_extra') &&
            data['daily_recap_id'] != null) {
          await handleDailyRecapChildFkViolation(
            db: db,
            table: tbl,
            data: data,
            onConflict: onConflict,
            findServerRecapIdByDate: (tanggal) async {
              final row = await client
                  .from('daily_recap')
                  .select('id')
                  .eq('tanggal', tanggal)
                  .maybeSingle();
              return row?['id']?.toString();
            },
            findServerRecapIdById: (recapId) async {
              final row = await client
                  .from('daily_recap')
                  .select('id')
                  .eq('id', recapId)
                  .maybeSingle();
              return row?['id']?.toString();
            },
            upsertFn: (t, d, oc) async {
              if (oc != null) {
                await client.from(t).upsert(d, onConflict: oc);
              } else {
                await client.from(t).upsert(d);
              }
            },
          );
          return;
        }
        rethrow;
      }
    }

    Future<void> upsertBatch(
      String tbl,
      List<Map<String, dynamic>> rows,
      String? onConflict,
    ) async {
      if (onConflict != null) {
        await client.from(tbl).upsert(rows, onConflict: onConflict);
      } else {
        await client.from(tbl).upsert(rows);
      }
    }

    return pushTableBatchedWithAdapter(db, table, upsertBatch, upsertSingle);
  }

  static String? _businessKeyForTable(
      String table, Map<String, dynamic> data) {
    switch (table) {
      case 'daily_recap':
        return data['tanggal']?.toString();
      case 'task_completions':
        if (data['task_id'] == null || data['tanggal'] == null) return null;
        return '${data['task_id']}|${data['tanggal']}';
      case 'asset_valuations':
        if (data['account_id'] == null || data['date'] == null) return null;
        return '${data['account_id']}|${data['date']}';
      case 'vehicle_logs':
        if (data['vehicle_id'] == null || data['tanggal'] == null) return null;
        return '${data['vehicle_id']}|${data['tanggal']}';
      case 'goal_accounts':
        if (data['goal_id'] == null || data['account_id'] == null) return null;
        return '${data['goal_id']}|${data['account_id']}';
      default:
        return null;
    }
  }

  /// Menulis satu chunk hasil pull ke SQLite dalam 1 transaksi + batch.
  /// Mengambil daftar `is_synced=0` dan peta kunci UNIQUE bisnis sekali di awal,
  /// sehingga tidak ada ribuan SELECT/INSERT terpisah di Windows FFI.
  @visibleForTesting
  static Future<void> applyPulledRowsInBatch(
    Database db,
    String table,
    List<Map<String, dynamic>> remoteRows, {
    Set<String> pendingDeletions = const {},
  }) async {
    if (remoteRows.isEmpty) return;

    final pk = _pk[table] ?? 'id';
    final cols = await _localCols(db, table);
    final hasIsSynced = cols.contains('is_synced');
    final boolCols = _boolCols[table] ?? const <String>[];

    // Untuk daily_recap, rekonsiliasi ID yang tanggalnya sama dengan ID berbeda
    // harus dilakukan sebelum membuka transaksi batch karena reconcileDailyRecapId
    // memakai transaksi internalnya sendiri.
    final reconciledLocalIds = <String, String>{};
    if (table == 'daily_recap') {
      final existingRecaps = await db.query(
        'daily_recap',
        columns: hasIsSynced ? ['id', 'tanggal', 'is_synced'] : ['id', 'tanggal'],
      );
      final byTanggal = <String, ({String id, int isSynced})>{};
      for (final r in existingRecaps) {
        final tgl = r['tanggal']?.toString();
        if (tgl != null) {
          byTanggal[tgl] = (
            id: r['id'].toString(),
            isSynced: hasIsSynced ? ((r['is_synced'] as int?) ?? 1) : 1,
          );
        }
      }
      for (final rr in remoteRows) {
        final id = rr[pk].toString();
        if (pendingDeletions.contains(id)) continue;
        final tgl = rr['tanggal']?.toString();
        if (tgl != null && byTanggal.containsKey(tgl)) {
          final existing = byTanggal[tgl]!;
          if (existing.id != id) {
            await reconcileDailyRecapId(db, oldId: existing.id, newId: id);
            reconciledLocalIds[id] =
                existing.isSynced == 1 ? 'update' : 'skip';
          }
        }
      }
    }

    await db.transaction((txn) async {
      // 1 SELECT untuk semua PK & status is_synced di tabel ini
      final localRows = await txn.query(
        table,
        columns: hasIsSynced ? [pk, 'is_synced'] : [pk],
      );
      final localIdSet = <String>{};
      final unsyncedIdSet = <String>{};
      for (final r in localRows) {
        final rid = r[pk].toString();
        localIdSet.add(rid);
        if (hasIsSynced && ((r['is_synced'] as int?) ?? 1) == 0) {
          unsyncedIdSet.add(rid);
        }
      }

      // 1 SELECT untuk kunci UNIQUE bisnis (jika tabel memilikinya)
      final businessMap = <String, ({String id, int isSynced})>{};
      if (table == 'task_completions' ||
          table == 'asset_valuations' ||
          table == 'vehicle_logs' ||
          table == 'goal_accounts') {
        final keyCols = switch (table) {
          'task_completions' => ['id', 'task_id', 'tanggal'],
          'asset_valuations' => ['id', 'account_id', 'date'],
          'vehicle_logs' => ['id', 'vehicle_id', 'tanggal'],
          'goal_accounts' => ['id', 'goal_id', 'account_id'],
          _ => <String>[],
        };
        final existingBiz = await txn.query(
          table,
          columns: [...keyCols, if (hasIsSynced) 'is_synced'],
        );
        for (final r in existingBiz) {
          final bKey = _businessKeyForTable(table, r);
          if (bKey != null) {
            businessMap[bKey] = (
              id: r['id'].toString(),
              isSynced: hasIsSynced ? ((r['is_synced'] as int?) ?? 1) : 1,
            );
          }
        }
      }

      final batch = txn.batch();
      for (final rr in remoteRows) {
        final id = rr[pk].toString();
        if (pendingDeletions.contains(id)) continue;

        final data = <String, dynamic>{};
        rr.forEach((k, v) {
          if (cols.contains(k)) data[k] = v;
        });
        for (final c in boolCols) {
          if (data[c] is bool) data[c] = (data[c] as bool) ? 1 : 0;
        }
        if (hasIsSynced) {
          data['is_synced'] = 1;
        }

        if (table == 'daily_recap' && reconciledLocalIds.containsKey(id)) {
          if (reconciledLocalIds[id] == 'update') {
            batch.update(table, data, where: '$pk = ?', whereArgs: [id]);
          }
          continue;
        }

        final bKey = _businessKeyForTable(table, data);
        if (bKey != null && businessMap.containsKey(bKey)) {
          final existing = businessMap[bKey]!;
          if (existing.id != id) {
            if (existing.isSynced == 1) {
              batch.delete(table, where: 'id = ?', whereArgs: [existing.id]);
              batch.insert(table, data);
              localIdSet.remove(existing.id);
              localIdSet.add(id);
              businessMap[bKey] = (id: id, isSynced: 1);
            }
            continue;
          }
        }

        if (!localIdSet.contains(id)) {
          batch.insert(table, data);
          localIdSet.add(id);
        } else if (!unsyncedIdSet.contains(id)) {
          batch.update(table, data, where: '$pk = ?', whereArgs: [id]);
        }
      }

      await batch.commit(noResult: true);
    });
  }

  static Future<void> _pullTable(String table) async {
    final client = _client;
    if (client == null) return;
    final db = await LocalDb.instance.database;
    if (!await _tableExists(db, table)) return;

    final pk = _pk[table] ?? 'id';
    final cols = await _localCols(db, table);

    final hasPendingTable = await _tableExists(db, 'pending_deletions');
    final pending = hasPendingTable
        ? (await db.query(
            'pending_deletions',
            columns: ['record_id'],
            where: 'table_name = ?',
            whereArgs: [table],
          ))
            .map((r) => r['record_id'] as String)
            .toSet()
        : <String>{};

    final prefs = await SharedPreferences.getInstance();
    final lastPullRaw = prefs.getString('$_lastPullPrefix$table');
    final lastPullAt =
        lastPullRaw != null ? DateTime.tryParse(lastPullRaw) : null;
    final canIncremental = lastPullAt != null && cols.contains('updated_at');
    final cutoffIso = canIncremental
        ? lastPullAt.subtract(const Duration(minutes: 5)).toUtc().toIso8601String()
        : null;
    final pullStartedAt = DateTime.now().toUtc();

    const pageSize = 1000; // batas default PostgREST
    var from = 0;
    while (true) {
      final base = client.from(table).select();
      final filtered = cutoffIso != null ? base.gt('updated_at', cutoffIso) : base;
      final chunk = await filtered.order(pk).range(from, from + pageSize - 1);

      await applyPulledRowsInBatch(
        db,
        table,
        List<Map<String, dynamic>>.from(chunk),
        pendingDeletions: pending,
      );

      if (chunk.length < pageSize) break;
      from += pageSize;
    }

    await prefs.setString(
      '$_lastPullPrefix$table',
      pullStartedAt.toIso8601String(),
    );
  }
}
