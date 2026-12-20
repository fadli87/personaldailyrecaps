import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sf_daily_recap/services/ledger_schema.dart';
import 'package:sf_daily_recap/services/local_db.dart';
import 'package:sf_daily_recap/services/sync_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  late Database db;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    SyncService.clearColCacheForTesting();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    for (final s in ledgerSchemaStatements) {
      await db.execute(s);
    }
    await db.execute('''
      CREATE TABLE IF NOT EXISTS daily_recap (
        id TEXT PRIMARY KEY,
        tanggal TEXT UNIQUE,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS petty_cash_item (
        id TEXT PRIMARY KEY,
        daily_recap_id TEXT NOT NULL,
        nominal INTEGER NOT NULL DEFAULT 0,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS pending_deletions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        table_name TEXT NOT NULL,
        record_id TEXT NOT NULL
      )
    ''');
    await LocalDb.ensureSchemaForTesting(db);
    LocalDb.setMockDatabase(db);
  });

  tearDown(() async {
    await db.close();
  });

  test('Poin AA: pushTableBatchedWithAdapter mengirim batch 100 baris & fallback per baris saat gagal',
      () async {
    final now = DateTime(2026, 12, 20).toIso8601String();
    await db.insert('accounts', {
      'id': 'acc-1',
      'name': 'Tunai',
      'kind': 'cash',
      'opening_balance': 100000,
      'is_active': 1,
      'sort_order': 1,
      'created_at': now,
      'updated_at': now,
      'is_synced': 1,
    });

    // Seed 120 transaksi is_synced = 0
    await db.transaction((txn) async {
      final batch = txn.batch();
      for (var i = 0; i < 120; i++) {
        batch.insert('transactions', {
          'id': 'tx-$i',
          'tanggal': '2026-12-20',
          'kind': 'expense',
          'amount': 1000,
          'account_id': 'acc-1',
          'activity': 'pribadi',
          'status': 'cleared',
          'created_at': now,
          'updated_at': now,
          'is_synced': 0,
        });
      }
      await batch.commit(noResult: true);
    });

    final batchSizes = <int>[];
    final failed = await SyncService.pushTableBatchedWithAdapter(
      db,
      'transactions',
      (tbl, rows, onConflict) async {
        batchSizes.add(rows.length);
      },
      (tbl, data, onConflict) async {},
    );

    expect(failed, 0);
    expect(batchSizes, [100, 20]);
    final remaining = await db.query('transactions', where: 'is_synced = 0');
    expect(remaining, isEmpty);

    // Uji fallback saat 1 batch gagal: 1 baris ditolak, baris lain tetap sukses
    for (var i = 0; i < 5; i++) {
      await db.insert('transactions', {
        'id': 'tx-err-$i',
        'tanggal': '2026-12-20',
        'kind': 'expense',
        'amount': 500,
        'account_id': 'acc-1',
        'activity': 'pribadi',
        'status': 'cleared',
        'created_at': now,
        'updated_at': now,
        'is_synced': 0,
      });
    }

    final failed2 = await SyncService.pushTableBatchedWithAdapter(
      db,
      'transactions',
      (tbl, rows, onConflict) async {
        throw Exception('Batch error');
      },
      (tbl, data, onConflict) async {
        if (data['id'] == 'tx-err-2') {
          throw Exception('Baris tx-err-2 ditolak server');
        }
      },
    );

    expect(failed2, 1);
    final stillUnsynced =
        await db.query('transactions', where: 'is_synced = 0');
    expect(stillUnsynced.length, 1);
    expect(stillUnsynced.first['id'], 'tx-err-2');
    final failures = await db.query('sync_failures');
    expect(failures.any((f) => f['record_id'] == 'tx-err-2'), isTrue);
  });

  test('Poin AA: applyPulledRowsInBatch menjaga is_synced=0 lokal & rekonsiliasi UNIQUE',
      () async {
    final now = DateTime(2026, 12, 20).toIso8601String();
    await db.insert('accounts', {
      'id': 'acc-local-unsynced',
      'name': 'Dompet Lokal Baru',
      'kind': 'cash',
      'opening_balance': 50000,
      'is_active': 1,
      'sort_order': 1,
      'created_at': now,
      'updated_at': now,
      'is_synced': 0,
    });
    await db.insert('accounts', {
      'id': 'acc-synced',
      'name': 'BCA Lama',
      'kind': 'bank',
      'opening_balance': 200000,
      'is_active': 1,
      'sort_order': 2,
      'created_at': now,
      'updated_at': now,
      'is_synced': 1,
    });

    await SyncService.applyPulledRowsInBatch(
      db,
      'accounts',
      [
        {
          'id': 'acc-local-unsynced',
          'name': 'Nama Server (Harus Diabaikan)',
          'kind': 'cash',
          'opening_balance': 0,
          'is_active': true,
          'sort_order': 1,
          'created_at': now,
          'updated_at': now,
        },
        {
          'id': 'acc-synced',
          'name': 'BCA Updated',
          'kind': 'bank',
          'opening_balance': 250000,
          'is_active': true,
          'sort_order': 2,
          'created_at': now,
          'updated_at': now,
        },
        {
          'id': 'acc-new-remote',
          'name': 'Mandiri Baru',
          'kind': 'bank',
          'opening_balance': 300000,
          'is_active': true,
          'sort_order': 3,
          'created_at': now,
          'updated_at': now,
        },
        {
          'id': 'acc-pending-delete',
          'name': 'Harus Dilewati',
          'kind': 'cash',
          'opening_balance': 1000,
          'is_active': true,
          'sort_order': 4,
          'created_at': now,
          'updated_at': now,
        },
      ],
      pendingDeletions: {'acc-pending-delete'},
    );

    final all = await db.query('accounts', orderBy: 'sort_order ASC');
    expect(all.length, 3);
    expect(all[0]['name'], 'Dompet Lokal Baru');
    expect(all[0]['is_synced'], 0);
    expect(all[1]['name'], 'BCA Updated');
    expect(all[1]['opening_balance'], 250000);
    expect(all[2]['id'], 'acc-new-remote');
  });

  test('Poin AA: resetPullCursors menghapus seluruh cursor last_pull_at',
      () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('sync_last_pull_transactions', '2026-12-20T00:00:00Z');
    await prefs.setString('sync_last_pull_accounts', '2026-12-20T00:00:00Z');

    await SyncService.resetPullCursors();

    expect(prefs.getString('sync_last_pull_transactions'), isNull);
    expect(prefs.getString('sync_last_pull_accounts'), isNull);
  });
}
