import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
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

/// Sinkronisasi SQLite <-> Supabase.
/// - Baris lokal `is_synced = 0` tidak ditimpa oleh pull.
/// - Isolasi per baris pada push: 1 baris gagal tidak memblokir baris lain.
/// - Detail error PostgREST (code, message, details, hint) direkam ke tabel lokal `sync_failures`.
/// - Mendukung semua 16 tabel termasuk goals, goal_accounts, debts, debt_entries, asset_valuations.
class SyncService {
  static const String _lastSuccessPrefsKey = 'sync_last_success_at';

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

  static Future<void> sync() => singleFlightSync(_runSync);

  static Future<void> _runSync() async {
    final client = _client;
    if (client == null) return;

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

    // 1. Penghapusan dulu agar data yang dihapus tidak dibuat ulang.
    await guard('hapus', _syncDeletions);

    // 2. Push perubahan lokal (terisolasi per baris).
    int rowFailures = 0;
    for (final t in syncOrder) {
      try {
        rowFailures += await _pushTable(t);
      } catch (e) {
        final formatted = formatSyncError(e);
        debugPrint('Sync push $t gagal: ${formatted.$2}');
        errors.add('push $t: ${formatted.$2}');
      }
    }

    // 3. Pull perubahan remote.
    for (final t in syncOrder) {
      await guard('pull $t', () => _pullTable(t));
    }

    // 4. Cermin dompet bersama dari Personal Finance (PF -> SF Daily),
    // dengan proteksi tidak menimpa opening_balance/opening_date akun terkunci.
    await guard('mirror pf_accounts', _mirrorPfAccounts);

    // 5. Bersihkan catatan kegagalan basi untuk baris yang sudah sinkron.
    await guard('cleanup sync_failures', () async {
      final db = await LocalDb.instance.database;
      await cleanupStaleSyncFailures(db);
    });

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
      throw StateError('Sinkronisasi sebagian gagal: ${summaryParts.join(', ')}');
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

    return pushTableWithAdapter(db, table, (tbl, data, onConflict) async {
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
    });
  }

  static Future<void> _pullTable(String table) async {
    final client = _client;
    if (client == null) return;
    final db = await LocalDb.instance.database;
    if (!await _tableExists(db, table)) return;

    final pk = _pk[table] ?? 'id';
    final cols = await _localCols(db, table);
    final boolCols = _boolCols[table] ?? const <String>[];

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

    const pageSize = 1000; // batas default PostgREST
    var from = 0;
    while (true) {
      final chunk = await client
          .from(table)
          .select()
          .order(pk)
          .range(from, from + pageSize - 1);

      for (final rr in chunk) {
        final id = rr[pk].toString();
        if (pending.contains(id)) continue;

        // Buang kolom yang tidak ada di SQLite (mis. user_id), konversi boolean.
        final data = <String, dynamic>{};
        rr.forEach((k, v) {
          if (cols.contains(k)) data[k] = v;
        });
        for (final c in boolCols) {
          if (data[c] is bool) data[c] = (data[c] as bool) ? 1 : 0;
        }
        if (cols.contains('is_synced')) {
          data['is_synced'] = 1;
        }

        // Penanganan khusus UNIQUE(tanggal) pada daily_recap saat pull
        if (table == 'daily_recap' && data['tanggal'] != null) {
          final byKey = await db.query(
            'daily_recap',
            columns: ['id', 'is_synced'],
            where: 'tanggal = ?',
            whereArgs: [data['tanggal']],
            limit: 1,
          );
          if (byKey.isNotEmpty) {
            final localId = byKey.first['id'] as String;
            final localSynced = (byKey.first['is_synced'] as int?) ?? 1;
            if (localId != id) {
              await reconcileDailyRecapId(db, oldId: localId, newId: id);
              if (localSynced == 1) {
                await db.update('daily_recap', data, where: 'id = ?', whereArgs: [id]);
              }
              continue;
            }
          }
        }

        // Penanganan khusus UNIQUE(task_id, tanggal) pada task_completions saat pull
        if (table == 'task_completions' &&
            data['task_id'] != null &&
            data['tanggal'] != null) {
          final byKey = await db.query(
            'task_completions',
            columns: ['id', 'is_synced'],
            where: 'task_id = ? AND tanggal = ?',
            whereArgs: [data['task_id'], data['tanggal']],
            limit: 1,
          );
          if (byKey.isNotEmpty) {
            final localId = byKey.first['id'] as String;
            final localSynced = (byKey.first['is_synced'] as int?) ?? 1;
            if (localId != id) {
              if (localSynced == 1) {
                await db.delete('task_completions',
                    where: 'id = ?', whereArgs: [localId]);
                await db.insert('task_completions', data);
              }
              continue;
            }
          }
        }

        // Penanganan khusus UNIQUE(account_id, date) pada asset_valuations saat pull
        if (table == 'asset_valuations' &&
            data['account_id'] != null &&
            data['date'] != null) {
          final byKey = await db.query(
            'asset_valuations',
            columns: ['id', 'is_synced'],
            where: 'account_id = ? AND date = ?',
            whereArgs: [data['account_id'], data['date']],
            limit: 1,
          );
          if (byKey.isNotEmpty) {
            final localId = byKey.first['id'] as String;
            final localSynced = (byKey.first['is_synced'] as int?) ?? 1;
            if (localId != id) {
              if (localSynced == 1) {
                await db.delete('asset_valuations',
                    where: 'id = ?', whereArgs: [localId]);
                await db.insert('asset_valuations', data);
              }
              continue;
            }
          }
        }

        // Penanganan khusus UNIQUE(vehicle_id, tanggal) saat pull agar tidak konflik id lokal
        if (table == 'vehicle_logs' &&
            data['vehicle_id'] != null &&
            data['tanggal'] != null) {
          final byKey = await db.query(
            'vehicle_logs',
            columns: ['id', 'is_synced'],
            where: 'vehicle_id = ? AND tanggal = ?',
            whereArgs: [data['vehicle_id'], data['tanggal']],
            limit: 1,
          );
          if (byKey.isNotEmpty) {
            final localId = byKey.first['id'] as String;
            final localSynced = (byKey.first['is_synced'] as int?) ?? 1;
            if (localId != id) {
              if (localSynced == 1) {
                await db.delete('vehicle_logs',
                    where: 'id = ?', whereArgs: [localId]);
                await db.insert('vehicle_logs', data);
              }
              continue;
            }
          }
        }

        // Penanganan khusus UNIQUE(goal_id, account_id) saat pull
        if (table == 'goal_accounts' &&
            data['goal_id'] != null &&
            data['account_id'] != null) {
          final byKey = await db.query(
            'goal_accounts',
            columns: ['id', 'is_synced'],
            where: 'goal_id = ? AND account_id = ?',
            whereArgs: [data['goal_id'], data['account_id']],
            limit: 1,
          );
          if (byKey.isNotEmpty) {
            final localId = byKey.first['id'] as String;
            final localSynced = (byKey.first['is_synced'] as int?) ?? 1;
            if (localId != id) {
              if (localSynced == 1) {
                await db.delete('goal_accounts',
                    where: 'id = ?', whereArgs: [localId]);
                await db.insert('goal_accounts', data);
              }
              continue;
            }
          }
        }

        final local = await db.query(
          table,
          columns: cols.contains('is_synced') ? ['is_synced'] : [pk],
          where: '$pk = ?',
          whereArgs: [id],
        );
        if (local.isEmpty) {
          await db.insert(table, data);
        } else if (!cols.contains('is_synced') ||
            (local.first['is_synced'] as int) == 1) {
          await db.update(table, data, where: '$pk = ?', whereArgs: [id]);
        }
      }

      if (chunk.length < pageSize) break;
      from += pageSize;
    }
  }
}
