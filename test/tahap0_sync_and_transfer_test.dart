import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:sf_daily_recap/logic/ledger_math.dart';
import 'package:sf_daily_recap/models/account.dart';
import 'package:sf_daily_recap/models/debt.dart';
import 'package:sf_daily_recap/models/goal.dart';
import 'package:sf_daily_recap/models/ledger_transaction.dart';
import 'package:sf_daily_recap/models/vehicle.dart';
import 'package:sf_daily_recap/models/vehicle_log.dart';
import 'package:sf_daily_recap/services/backup_service.dart';
import 'package:sf_daily_recap/services/debt_service.dart';
import 'package:sf_daily_recap/services/finance_report_service.dart';
import 'package:sf_daily_recap/services/goal_service.dart';
import 'package:sf_daily_recap/services/ledger_schema.dart';
import 'package:sf_daily_recap/services/ledger_service.dart';
import 'package:sf_daily_recap/services/local_db.dart';
import 'package:sf_daily_recap/services/sync_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  sqfliteFfiInit();

  late Database db;
  late LedgerService ledgerService;
  late FinanceReportService reportService;
  late GoalService goalService;
  late DebtService debtService;
  late Account bcaUtama;
  late Account bcaCadangan;
  late Account tunai;
  late Vehicle aerox;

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
    await db.execute('''
      CREATE TABLE IF NOT EXISTS daily_recap (
        id TEXT PRIMARY KEY,
        tanggal TEXT UNIQUE,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS daily_order (
        id TEXT PRIMARY KEY,
        daily_recap_id TEXT NOT NULL,
        urutan INTEGER NOT NULL DEFAULT 0,
        income REAL NOT NULL DEFAULT 0,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS daily_extra (
        daily_recap_id TEXT PRIMARY KEY,
        tip REAL NOT NULL DEFAULT 0,
        insentif REAL NOT NULL DEFAULT 0,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS petty_cash_item (
        id TEXT PRIMARY KEY,
        daily_recap_id TEXT NOT NULL,
        denom TEXT NOT NULL,
        qty INTEGER NOT NULL DEFAULT 0,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await LocalDb.ensureSchemaForTesting(db);
    LocalDb.setMockDatabase(db);

    ledgerService = LedgerService();
    reportService = FinanceReportService(ledgerService: ledgerService);
    goalService = GoalService();
    debtService = DebtService();

    // Bersihkan seed default agar tes deterministik
    await db.delete('goal_accounts');
    await db.delete('goals');
    await db.delete('accounts');

    bcaUtama = Account.create(
      name: 'BCA Utama',
      kind: 'bank',
      walletKey: 'bca_utama',
      openingBalance: 1000000,
    );
    bcaCadangan = Account.create(
      name: 'BCA Cadangan',
      kind: 'bank',
      walletKey: 'bca_cadangan',
      openingBalance: 0,
    );
    tunai = Account.create(
      name: 'Tunai',
      kind: 'cash',
      walletKey: 'cash',
      openingBalance: 100000,
    );
    await ledgerService.saveAccount(bcaUtama);
    await ledgerService.saveAccount(bcaCadangan);
    await ledgerService.saveAccount(tunai);

    aerox = Vehicle.create(name: 'Aerox', odoInitial: 1700);
    await ledgerService.saveVehicle(aerox);
  });

  tearDown(() async {
    LocalDb.setMockDatabase(null);
    await db.close();
  });

  test('0.2 dua kali input Km Hari Ini untuk motor+tanggal sama mempertahankan id & tidak dobel',
      () async {
    final first = VehicleLog.create(
      vehicleId: aerox.id,
      tanggal: DateTime(2026, 11, 29),
      odoEnd: 1809,
      kmKanvasing: 25,
    );
    await ledgerService.saveVehicleLog(first);

    final second = VehicleLog.create(
      vehicleId: aerox.id,
      tanggal: DateTime(2026, 11, 29),
      odoEnd: 1835,
      kmKanvasing: 51,
    );
    expect(second.id, isNot(equals(first.id)));
    await ledgerService.saveVehicleLog(second);

    final rows = await db.query(
      'vehicle_logs',
      where: 'vehicle_id = ? AND tanggal = ?',
      whereArgs: [aerox.id, '2026-11-29'],
    );
    expect(rows.length, 1);
    expect(rows.first['id'], first.id); // ID lama dipertahankan!
    expect((rows.first['odo_end'] as num).toDouble(), 1835.0);
    expect(rows.first['is_synced'], 0);

    // Pastikan push mengirim onConflict = 'vehicle_id,tanggal'
    String? capturedConflict;
    final failed = await SyncService.pushTableWithAdapter(
      db,
      'vehicle_logs',
      (table, data, onConflict) async {
        capturedConflict = onConflict;
      },
    );
    expect(failed, 0);
    expect(capturedConflict, 'vehicle_id,tanggal');
  });

  test('0.3 & 0.4 satu transaksi ditolak server tidak memblokir transaksi lain dan mencatat detail error',
      () async {
    final tx1 = LedgerTransaction.create(
      tanggal: DateTime(2026, 11, 30),
      kind: 'income',
      amount: 3961848,
      accountId: bcaUtama.id,
      activity: 'kanvasing',
      category: 'Gapok',
      note: 'gapok + booster',
    );
    final tx2Bad = LedgerTransaction.create(
      tanggal: DateTime(2026, 11, 30),
      kind: 'expense',
      amount: 50000,
      accountId: tunai.id,
      activity: 'kendaraan',
      category: 'BBM',
      note: 'transaksi bermasalah',
    );
    final tx3 = LedgerTransaction.create(
      tanggal: DateTime(2026, 11, 30),
      kind: 'transfer',
      amount: 200000,
      accountId: bcaUtama.id,
      toAccountId: tunai.id,
      pool: 'utama',
      toPool: 'utama',
      note: 'tarik ATM',
    );

    await ledgerService.addTransaction(tx1);
    await ledgerService.addTransaction(tx2Bad);
    await ledgerService.addTransaction(tx3);

    final pushedIds = <String>[];
    final failedCount = await SyncService.pushTableWithAdapter(
      db,
      'transactions',
      (table, data, onConflict) async {
        if (data['id'] == tx2Bad.id) {
          throw const PostgrestException(
            message: 'Could not find column source_type',
            code: 'PGRST204',
            details: 'Bad Request',
            hint: 'Run migration',
          );
        }
        pushedIds.add(data['id'] as String);
      },
    );

    expect(failedCount, 1);
    expect(pushedIds, containsAll(<String>[tx1.id, tx3.id]));
    expect(pushedIds, isNot(contains(tx2Bad.id)));

    // Status jujur harus melaporkan 1 failure & 1 pending transaksi
    final status = await SyncService.getSyncStatus(db);
    expect(status.hasFailures, isTrue);
    expect(status.failures.length, 1);
    expect(status.failures.first.tableName, 'transactions');
    expect(status.failures.first.recordId, tx2Bad.id);
    expect(status.failures.first.errorCode, 'PGRST204');
    expect(status.failures.first.errorMessage, contains('Could not find column source_type'));
    expect(status.failures.first.errorMessage, contains('details=Bad Request'));
    expect(status.failures.first.errorMessage, contains('hint=Run migration'));
    expect(status.failures.first.attempts, 1);
    expect(status.pendingByTable['transactions'], 1);

    // Sync ulang setelah server diperbaiki -> tx2Bad berhasil & sync_failures bersih
    final retryPushed = <String>[];
    final failedRetry = await SyncService.pushTableWithAdapter(
      db,
      'transactions',
      (table, data, onConflict) async {
        retryPushed.add(data['id'] as String);
      },
    );
    expect(failedRetry, 0);
    expect(retryPushed, equals(<String>[tx2Bad.id])); // Tidak mengirim ulang tx1 & tx3!

    final statusAfter = await SyncService.getSyncStatus(db);
    expect(statusAfter.hasFailures, isFalse);
    expect(statusAfter.pendingByTable.containsKey('transactions'), isFalse);
  });

  test('Tabel baru (goals, goal_accounts, debts, debt_entries, asset_valuations) masuk urutan FK & konversi bool benar',
      () async {
    // Verifikasi urutan FK
    const order = SyncService.syncOrder;
    expect(order.indexOf('accounts'), lessThan(order.indexOf('asset_valuations')));
    expect(order.indexOf('accounts'), lessThan(order.indexOf('goal_accounts')));
    expect(order.indexOf('goals'), lessThan(order.indexOf('goal_accounts')));
    expect(order.indexOf('debts'), lessThan(order.indexOf('debt_entries')));
    expect(order.indexOf('transactions'), lessThan(order.indexOf('debt_entries')));

    // Simpan goal + debt + pembayaran debt
    final goal = Goal.create(
      name: 'Ambil Motor CB150R',
      type: GoalType.savings,
      targetAmount: 5000000,
      targetDate: DateTime(2027, 2, 28),
      showOnHome: true,
    );
    await goalService.saveGoal(goal, [bcaUtama.id, bcaCadangan.id]);

    final debt = Debt.create(
      name: 'Cicilan HP',
      kind: DebtKind.cicilan,
      totalOwed: 1500000,
    );
    await debtService.saveDebt(debt);
    await debtService.payDebt(
      debtId: debt.id,
      amount: 300000,
      sourceAccountId: bcaUtama.id,
      date: DateTime(2026, 12, 1),
      note: 'Cicilan 1',
    );

    final pushedGoals = <Map<String, dynamic>>[];
    final pushedLinks = <Map<String, dynamic>>[];
    final pushedDebts = <Map<String, dynamic>>[];
    final pushedDebtEntries = <Map<String, dynamic>>[];

    await SyncService.pushTableWithAdapter(db, 'goals', (t, d, oc) async {
      pushedGoals.add(d);
    });
    await SyncService.pushTableWithAdapter(db, 'goal_accounts', (t, d, oc) async {
      expect(oc, 'goal_id,account_id');
      expect(LocalDb.isValidUuid(d['id'] as String), isTrue);
      pushedLinks.add(d);
    });
    await SyncService.pushTableWithAdapter(db, 'debts', (t, d, oc) async {
      pushedDebts.add(d);
    });
    await SyncService.pushTableWithAdapter(db, 'debt_entries', (t, d, oc) async {
      pushedDebtEntries.add(d);
    });

    expect(pushedGoals.length, 1);
    expect(pushedGoals.first['show_on_home'], isA<bool>());
    expect(pushedGoals.first['show_on_home'], isTrue);
    expect(pushedLinks.length, 2);
    expect(pushedDebts.length, 1);
    expect(pushedDebtEntries.length, 1);
  });

  test('Migrasi defensif memperbaiki ID non-UUID lama di goals & goal_accounts',
      () async {
    final now = DateTime.now().toIso8601String();
    await db.insert('goals', {
      'id': 'goal_cb150r_default',
      'name': 'Ambil Motor CB150R',
      'type': 'savings',
      'target_amount': 5000000,
      'start_amount': 0,
      'start_date': '2026-11-29',
      'show_on_home': 1,
      'status': 'active',
      'created_at': now,
      'updated_at': now,
      'is_synced': 1,
    });
    await db.insert('goal_accounts', {
      'id': 'goal_cb150r_default_${bcaUtama.id}',
      'goal_id': 'goal_cb150r_default',
      'account_id': bcaUtama.id,
      'created_at': now,
      'is_synced': 1,
    });

    await LocalDb.ensureSchemaForTesting(db);

    final goals = await db.query('goals');
    final links = await db.query('goal_accounts');
    expect(goals.length, 1);
    expect(LocalDb.isValidUuid(goals.first['id'] as String), isTrue);
    expect(goals.first['is_synced'], 0);
    expect(links.length, 1);
    expect(LocalDb.isValidUuid(links.first['id'] as String), isTrue);
    expect(links.first['goal_id'], goals.first['id']);
    expect(links.first['is_synced'], 0);
  });

  test('Transfer ke Dana Cadangan tidak disimpan sebagai kendaraan & tidak mengubah Biaya Kendaraan',
      () async {
    // 1. Biaya BBM asli Rp 50.000
    await ledgerService.addTransaction(LedgerTransaction.create(
      tanggal: DateTime(2026, 11, 30),
      kind: 'expense',
      amount: 50000,
      accountId: tunai.id,
      activity: 'kendaraan',
      category: 'BBM',
      vehicleId: aerox.id,
    ));

    // 2. Transfer ke BCA Cadangan Rp 500.000 (bahkan jika pemanggil sempat mengisi activity='kendaraan')
    final transferTx = LedgerTransaction.create(
      tanggal: DateTime(2026, 11, 30),
      kind: 'transfer',
      amount: 500000,
      accountId: bcaUtama.id,
      toAccountId: bcaCadangan.id,
      pool: 'utama',
      toPool: 'utama',
      activity: 'kendaraan',
      note: 'cadangan',
    );
    await ledgerService.addTransaction(transferTx);

    // Cek nilai di database: transfer tidak boleh punya activity='kendaraan'
    final savedRows = await db.query(
      'transactions',
      where: 'id = ?',
      whereArgs: [transferTx.id],
    );
    expect(savedRows.length, 1);
    expect(savedRows.first['activity'], isNot('kendaraan'));
    expect(savedRows.first['vehicle_id'], isNull);

    // Cek rumus sumVehicleCost & FinanceReportService: Biaya Kendaraan tetap Rp 50.000!
    final summary = await reportService.getMonthSummary(DateTime(2026, 11, 1));
    expect(summary.totalVehicleCost, 50000);

    // Cek juga fungsi murni sumVehicleCost bila ada data lama transfer dengan activity='kendaraan'
    final pureCost = sumVehicleCost([
      const LedgerTx(kind: 'expense', amount: 50000, activity: 'kendaraan'),
      const LedgerTx(kind: 'transfer', amount: 500000, activity: 'kendaraan'),
      const LedgerTx(kind: 'income', amount: 100000, activity: 'kendaraan'),
    ]);
    expect(pureCost, 50000);
  });

  test('0.1 Ekspor cadangan lokal JSON memuat seluruh tabel lokal secara valid',
      () async {
    await ledgerService.addTransaction(LedgerTransaction.create(
      tanggal: DateTime(2026, 11, 30),
      kind: 'income',
      amount: 100000,
      accountId: tunai.id,
      activity: 'ojol',
    ));

    final jsonStr = await BackupService.exportLocalBackupJson(db);
    final decoded = jsonDecode(jsonStr) as Map<String, dynamic>;

    expect(decoded['app'], 'sf_daily');
    expect(decoded['exported_at'], isNotNull);
    final tables = decoded['tables'] as Map<String, dynamic>;
    final counts = decoded['counts'] as Map<String, dynamic>;

    for (final t in SyncService.syncOrder) {
      expect(tables.containsKey(t), isTrue, reason: 'Tabel $t wajib ada di backup JSON');
    }
    expect(tables.containsKey('pending_deletions'), isTrue);
    expect(tables.containsKey('sync_failures'), isTrue);
    expect(counts['accounts'], 3);
    expect(counts['transactions'], 1);
  });

  test('0.7a single-flight lock menggabungkan dua sync paralel menjadi satu eksekusi',
      () async {
    int runCount = 0;
    Future<void> fakeRunner() async {
      runCount++;
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }

    await Future.wait([
      SyncService.singleFlightSync(fakeRunner),
      SyncService.singleFlightSync(fakeRunner),
      SyncService.singleFlightSync(fakeRunner),
    ]);

    expect(runCount, 1);

    // Panggilan berikutnya setelah selesai harus berjalan normal kembali
    await SyncService.singleFlightSync(fakeRunner);
    expect(runCount, 2);
  });

  test('0.7b daily_recap push memakai onConflict=tanggal dan rekonsiliasi id server ke tabel anak',
      () async {
    await db.insert('daily_recap', {
      'id': 'local-recap-1',
      'tanggal': '2026-12-02',
      'is_synced': 0,
    });
    await db.insert('daily_order', {
      'id': 'order-1',
      'daily_recap_id': 'local-recap-1',
      'urutan': 1,
      'income': 15000,
      'is_synced': 0,
    });
    await db.insert('daily_extra', {
      'daily_recap_id': 'local-recap-1',
      'tip': 5000,
      'insentif': 0,
      'is_synced': 0,
    });
    await db.insert('petty_cash_item', {
      'id': 'pci-1',
      'daily_recap_id': 'local-recap-1',
      'denom': '50000',
      'qty': 2,
      'is_synced': 0,
    });

    // Simulasikan rekonsiliasi ke id server saat bentrok tanggal
    await SyncService.reconcileDailyRecapId(
      db,
      oldId: 'local-recap-1',
      newId: 'server-recap-99',
    );

    final recaps = await db.query('daily_recap');
    expect(recaps.length, 1);
    expect(recaps.first['id'], 'server-recap-99');

    final orders = await db.query('daily_order');
    expect(orders.first['daily_recap_id'], 'server-recap-99');
    final extras = await db.query('daily_extra');
    expect(extras.first['daily_recap_id'], 'server-recap-99');
    final pcis = await db.query('petty_cash_item');
    expect(pcis.first['daily_recap_id'], 'server-recap-99');

    // Push daily_recap mengirim onConflict: 'tanggal'
    String? receivedOnConflict;
    final failures = await SyncService.pushTableWithAdapter(
      db,
      'daily_recap',
      (table, data, onConflict) async {
        receivedOnConflict = onConflict;
      },
    );
    expect(failures, 0);
    expect(receivedOnConflict, 'tanggal');
  });

  test('0.7c cleanupStaleSyncFailures membersihkan kegagalan basi yang sudah is_synced=1',
      () async {
    await db.insert('daily_recap', {
      'id': 'bdc167a7-1111-2222-3333-444444444444',
      'tanggal': '2026-12-02',
      'is_synced': 1,
    });
    await db.insert('sync_failures', {
      'table_name': 'daily_recap',
      'record_id': 'bdc167a7-1111-2222-3333-444444444444',
      'error_code': '23505',
      'error_message': 'duplicate key daily_recap_tanggal_key',
      'attempts': 1,
      'updated_at': DateTime.now().toIso8601String(),
    });

    // Kegagalan nyata (baris masih is_synced = 0) harus tetap dipertahankan
    final nowIso = DateTime.now().toIso8601String();
    await db.insert('transactions', {
      'id': 'tx-real-fail',
      'tanggal': '2026-12-02',
      'kind': 'expense',
      'amount': 10000,
      'account_id': tunai.id,
      'activity': 'pribadi',
      'status': 'cleared',
      'created_at': nowIso,
      'updated_at': nowIso,
      'is_synced': 0,
    });
    await db.insert('sync_failures', {
      'table_name': 'transactions',
      'record_id': 'tx-real-fail',
      'error_code': '400',
      'error_message': 'bad request',
      'attempts': 1,
      'updated_at': DateTime.now().toIso8601String(),
    });

    final removed = await SyncService.cleanupStaleSyncFailures(db);
    expect(removed, 1);

    final status = await SyncService.getSyncStatus(db);
    expect(status.failures.length, 1);
    expect(status.failures.first.recordId, 'tx-real-fail');
  });

  test('23503 cabang 1: induk daily_recap ada di lokal tapi belum di server -> push induk & ulangi anak',
      () async {
    await db.insert('daily_recap', {
      'id': 'recap-local-1',
      'tanggal': '2026-12-02',
      'is_synced': 1, // sempat tertandai synced padahal belum ada di server
    });
    await db.insert('petty_cash_item', {
      'id': 'pci-c1',
      'daily_recap_id': 'recap-local-1',
      'denom': '50000',
      'qty': 2,
      'is_synced': 0,
    });

    final serverRecaps = <String>{};
    final pushedItems = <String>[];

    final failures = await SyncService.pushTableWithAdapter(
      db,
      'petty_cash_item',
      (tbl, data, onConflict) async {
        if (tbl == 'daily_recap') {
          serverRecaps.add(data['id'].toString());
          return;
        }
        if (!serverRecaps.contains(data['daily_recap_id'])) {
          await SyncService.handleDailyRecapChildFkViolation(
            db: db,
            table: tbl,
            data: data,
            onConflict: onConflict,
            findServerRecapIdByDate: (_) async => null,
            findServerRecapIdById: (id) async =>
                serverRecaps.contains(id) ? id : null,
            upsertFn: (t, d, oc) async {
              if (t == 'daily_recap') {
                serverRecaps.add(d['id'].toString());
              } else if (serverRecaps.contains(d['daily_recap_id'])) {
                pushedItems.add(d['id'].toString());
              }
            },
          );
        }
      },
    );

    expect(failures, 0);
    expect(serverRecaps, contains('recap-local-1'));
    expect(pushedItems, contains('pci-c1'));
    final pciRows = await db.query('petty_cash_item', where: 'id = ?', whereArgs: ['pci-c1']);
    expect(pciRows.first['is_synced'], 1);
  });

  test('23503 cabang 2: induk ada di server dengan ID berbeda -> rekonsiliasi ID & ulangi anak',
      () async {
    await db.insert('daily_recap', {
      'id': 'recap-old-id',
      'tanggal': '2026-12-03',
      'is_synced': 1,
    });
    await db.insert('petty_cash_item', {
      'id': 'pci-c2',
      'daily_recap_id': 'recap-old-id',
      'denom': '100000',
      'qty': 1,
      'is_synced': 0,
    });

    final serverRecaps = <String, String>{'2026-12-03': 'recap-server-id'};
    String? pushedChildParentId;

    final failures = await SyncService.pushTableWithAdapter(
      db,
      'petty_cash_item',
      (tbl, data, onConflict) async {
        await SyncService.handleDailyRecapChildFkViolation(
          db: db,
          table: tbl,
          data: data,
          onConflict: onConflict,
          findServerRecapIdByDate: (tgl) async => serverRecaps[tgl],
          findServerRecapIdById: (id) async =>
              serverRecaps.values.contains(id) ? id : null,
          upsertFn: (t, d, oc) async {
            if (t == 'petty_cash_item') {
              pushedChildParentId = d['daily_recap_id'].toString();
            }
          },
        );
      },
    );

    expect(failures, 0);
    expect(pushedChildParentId, 'recap-server-id');

    final recaps = await db.query('daily_recap');
    expect(recaps.length, 1);
    expect(recaps.first['id'], 'recap-server-id');
    expect(recaps.first['is_synced'], 1);

    final pci = await db.query('petty_cash_item', where: 'id = ?', whereArgs: ['pci-c2']);
    expect(pci.first['daily_recap_id'], 'recap-server-id');
    expect(pci.first['is_synced'], 1);
  });

  test('23503 cabang 3a: induk tidak ada di mana pun -> tetap tersimpan & tercatat gagal',
      () async {
    await db.insert('petty_cash_item', {
      'id': 'pci-orphan',
      'daily_recap_id': 'missing-recap-id',
      'denom': '20000',
      'qty': 3,
      'is_synced': 0,
    });

    final failures = await SyncService.pushTableWithAdapter(
      db,
      'petty_cash_item',
      (tbl, data, onConflict) async {
        await SyncService.handleDailyRecapChildFkViolation(
          db: db,
          table: tbl,
          data: data,
          onConflict: onConflict,
          findServerRecapIdByDate: (_) async => null,
          findServerRecapIdById: (_) async => null,
          upsertFn: (t, d, oc) async {},
        );
      },
    );

    expect(failures, 1);
    final pci = await db.query('petty_cash_item', where: 'id = ?', whereArgs: ['pci-orphan']);
    expect(pci.length, 1);
    expect(pci.first['is_synced'], 0);

    final status = await SyncService.getSyncStatus(db);
    expect(status.failures.length, 1);
    expect(status.failures.first.recordId, 'pci-orphan');
    expect(status.failures.first.errorMessage, contains('Induk rekap'));
  });

  test('23503 cabang 3b: cleanupOrphanRecapChildren tidak menghapus bila induk ada di server',
      () async {
    await db.insert('petty_cash_item', {
      'id': 'pci-on-server',
      'daily_recap_id': 'server-recap-id',
      'denom': '20000',
      'qty': 1,
      'is_synced': 0,
    });

    final skipped = await SyncService.cleanupOrphanRecapChildren(
      db,
      (_) async => true,
    );
    expect(skipped, 0);
    expect((await db.query('petty_cash_item')).length, 1);
  });

  test('23503 cabang 3c: cleanupOrphanRecapChildren menghapus bila induk tidak ada di lokal maupun server',
      () async {
    await db.insert('petty_cash_item', {
      'id': 'pci-orphan-del',
      'daily_recap_id': 'missing-recap-id',
      'denom': '20000',
      'qty': 3,
      'is_synced': 0,
    });
    await db.insert('sync_failures', {
      'table_name': 'petty_cash_item',
      'record_id': 'pci-orphan-del',
      'error_code': '23503',
      'error_message': 'Induk rekap tidak ditemukan',
      'attempts': 1,
      'updated_at': DateTime.now().toIso8601String(),
    });

    final removed = await SyncService.cleanupOrphanRecapChildren(
      db,
      (_) async => false,
    );
    expect(removed, 1);
    expect(await db.query('petty_cash_item'), isEmpty);
    expect((await SyncService.getSyncStatus(db)).failures, isEmpty);
  });

  test('23503 cabang 3d: cleanupOrphanRecapChildren tidak menghapus saat offline / error jaringan',
      () async {
    await db.insert('petty_cash_item', {
      'id': 'pci-offline',
      'daily_recap_id': 'missing-recap-id',
      'denom': '10000',
      'qty': 2,
      'is_synced': 0,
    });

    await expectLater(
      () => SyncService.cleanupOrphanRecapChildren(
        db,
        (_) async => throw Exception('Network unreachable'),
      ),
      throwsException,
    );
    expect((await db.query('petty_cash_item')).length, 1);

    // Saat offline tanpa Supabase client (serverHasParentFn null), juga harus melempar StateError
    await expectLater(
      () => SyncService.cleanupOrphanRecapChildren(db),
      throwsStateError,
    );
    expect((await db.query('petty_cash_item')).length, 1);
  });

  test('23503 cabang 3e: cleanupOrphanRecapChildren tidak menghapus baris dengan daily_recap_id NULL atau kosong',
      () async {
    await db.execute('DROP TABLE IF EXISTS daily_order');
    await db.execute('''
      CREATE TABLE daily_order (
        id TEXT PRIMARY KEY,
        daily_recap_id TEXT,
        urutan INTEGER NOT NULL DEFAULT 0,
        income REAL NOT NULL DEFAULT 0,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.insert('daily_order', {
      'id': 'ord-null-recap',
      'daily_recap_id': null,
      'urutan': 1,
      'income': 15000,
      'is_synced': 0,
    });
    await db.insert('petty_cash_item', {
      'id': 'pci-empty-recap',
      'daily_recap_id': '',
      'denom': '5000',
      'qty': 1,
      'is_synced': 0,
    });

    final removed = await SyncService.cleanupOrphanRecapChildren(
      db,
      (_) async => false,
    );
    expect(removed, 0);
    expect((await db.query('daily_order')).length, 1);
    expect((await db.query('petty_cash_item')).length, 1);
  });
}
