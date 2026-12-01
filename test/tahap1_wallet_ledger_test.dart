import 'package:flutter_test/flutter_test.dart';
import 'package:sf_daily_recap/models/account.dart';
import 'package:sf_daily_recap/models/daily_order.dart';
import 'package:sf_daily_recap/models/fuel_filling.dart';
import 'package:sf_daily_recap/models/goal.dart';
import 'package:sf_daily_recap/models/ledger_transaction.dart';
import 'package:sf_daily_recap/models/vehicle.dart';
import 'package:sf_daily_recap/models/vehicle_log.dart';
import 'package:sf_daily_recap/models/wallet_keys.dart';
import 'package:sf_daily_recap/services/finance_report_service.dart';
import 'package:sf_daily_recap/services/goal_service.dart';
import 'package:sf_daily_recap/services/ledger_schema.dart';
import 'package:sf_daily_recap/services/ledger_service.dart';
import 'package:sf_daily_recap/services/local_db.dart';
import 'package:sf_daily_recap/services/recap_service.dart';
import 'package:sf_daily_recap/services/sync_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late Database db;
  late LedgerService ledgerService;
  late FinanceReportService reportService;
  late RecapService recapService;
  late GoalService goalService;

  late Account accGrabTunai;
  late Account accCash;
  late Account accShopee;
  late Account accBcaUtama;
  late Account accSeabank;

  setUp(() async {
    SyncService.clearColCacheForTesting();
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    for (final s in ledgerSchemaStatements) {
      await db.execute(s);
    }
    await db.execute('''
      CREATE TABLE IF NOT EXISTS daily_recap (
        id TEXT PRIMARY KEY,
        tanggal TEXT UNIQUE,
        cash_awal REAL NOT NULL DEFAULT 0,
        saldo_awal_app REAL NOT NULL DEFAULT 0,
        saldo_awal_grab_kredit REAL NOT NULL DEFAULT 0,
        saldo_awal_grab_tunai REAL NOT NULL DEFAULT 0,
        saldo_awal_grab_ovo REAL NOT NULL DEFAULT 0,
        saldo_awal_mandiri REAL NOT NULL DEFAULT 0,
        saldo_awal_bca REAL NOT NULL DEFAULT 0,
        odo_start REAL NOT NULL DEFAULT 0,
        odo_end REAL NOT NULL DEFAULT 0,
        fuel_price_per_liter REAL NOT NULL DEFAULT 10000,
        kml_parameter REAL NOT NULL DEFAULT 45.5,
        status TEXT NOT NULL DEFAULT 'open',
        saldo_akhir_app_aktual REAL NOT NULL DEFAULT 0,
        saldo_akhir_grab_kredit_aktual REAL NOT NULL DEFAULT 0,
        saldo_akhir_grab_tunai_aktual REAL NOT NULL DEFAULT 0,
        saldo_akhir_grab_ovo_aktual REAL NOT NULL DEFAULT 0,
        saldo_akhir_mandiri_aktual REAL NOT NULL DEFAULT 0,
        saldo_akhir_bca_aktual REAL NOT NULL DEFAULT 0,
        catatan TEXT,
        created_at TEXT,
        updated_at TEXT,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS daily_order (
        id TEXT PRIMARY KEY,
        daily_recap_id TEXT NOT NULL,
        urutan INTEGER NOT NULL,
        platform TEXT,
        keterangan TEXT,
        income REAL NOT NULL DEFAULT 0,
        deduct_cash_app REAL NOT NULL DEFAULT 0,
        cust_pay REAL NOT NULL DEFAULT 0,
        cust_change REAL NOT NULL DEFAULT 0,
        saldo_top_up REAL NOT NULL DEFAULT 0,
        expense REAL NOT NULL DEFAULT 0,
        is_fuel_expense INTEGER NOT NULL DEFAULT 0,
        wallet_type TEXT NOT NULL DEFAULT 'shopeefood',
        topup_source TEXT NOT NULL DEFAULT 'cash',
        remark TEXT,
        odometer REAL,
        created_at TEXT,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS daily_extra (
        daily_recap_id TEXT PRIMARY KEY,
        tip REAL NOT NULL DEFAULT 0,
        insentif REAL NOT NULL DEFAULT 0,
        tip_wallet_type TEXT,
        insentif_wallet_type TEXT,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS fuel_fillings (
        id TEXT PRIMARY KEY,
        daily_recap_id TEXT NOT NULL,
        tanggal TEXT NOT NULL,
        liter REAL NOT NULL,
        harga_per_liter REAL NOT NULL DEFAULT 0,
        total_biaya REAL NOT NULL DEFAULT 0,
        odometer REAL,
        catatan TEXT,
        vehicle_id TEXT,
        created_at TEXT NOT NULL,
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

    ledgerService = LedgerService();
    reportService = FinanceReportService(ledgerService: ledgerService);
    recapService = RecapService();
    goalService = GoalService();

    await db.delete('goal_accounts');
    await db.delete('goals');
    await db.delete('accounts');

    // Sengaja masukkan Grab Tunai LEBIH DULU dari Tunai (kasus bug 1033 vs 10.000)
    accGrabTunai = Account.create(
      name: 'Grab Tunai',
      kind: 'ewallet',
      walletKey: WalletKeys.grabTunai,
      openingBalance: 1033,
      openingDate: DateTime(2026, 11, 29),
    );
    accCash = Account.create(
      name: 'Dompet Fisik Saya', // Sengaja bukan nama "Tunai" untuk uji anti-nama
      kind: 'cash',
      walletKey: WalletKeys.cash,
      openingBalance: 10000,
      openingDate: DateTime(2026, 11, 29),
    );
    accShopee = Account.create(
      name: 'ShopeePay Driver',
      kind: 'ewallet',
      walletKey: WalletKeys.shopeefood,
      openingBalance: 50000,
      openingDate: DateTime(2026, 11, 29),
    );
    accBcaUtama = Account.create(
      name: 'BCA Utama',
      kind: 'bank',
      walletKey: WalletKeys.bcaUtama,
      openingBalance: 6104,
      openingDate: DateTime(2026, 11, 29),
    );
    accSeabank = Account.create(
      name: 'seabank',
      kind: 'bank',
      walletKey: null, // Dompet pribadi tanpa wallet_key
      openingBalance: 250000,
      openingDate: DateTime(2026, 11, 29),
    );

    for (final a in [
      accGrabTunai,
      accCash,
      accShopee,
      accBcaUtama,
      accSeabank,
    ]) {
      await ledgerService.saveAccount(a);
    }
  });

  tearDown(() async {
    LocalDb.setMockDatabase(null);
    await db.close();
  });

  test('Poin 3 & M: Cash Awal = saldo Tunai (10.000) bukan Grab Tunai (1.033), dan Seabank ikut Total Likuiditas',
      () async {
    final cashBal = await ledgerService.getCashWalletBalance();
    expect(cashBal, 10000);

    final initialMap = await ledgerService.getRecapInitialBalances();
    expect(initialMap['cash'], 10000.0);
    expect(initialMap['grabTunai'], 1033.0);

    // Poin M: Total Likuiditas mencakup semua akun aktif TERMASUK Seabank
    final balances = await ledgerService.getAccountBalances();
    final totalLiquidity = balances.fold<int>(0, (sum, b) => sum + b.balance);
    expect(totalLiquidity, 1033 + 10000 + 50000 + 6104 + 250000);
    expect(balances.any((b) => b.accountId == accSeabank.id), isTrue);
  });

  test('Poin 4, A, B, C, D: Order atomik, tolak wallet tak dikenal, soft-delete tanpa yatim, tip/insentif masuk ledger',
      () async {
    const recapId = '11111111-1111-4111-8111-111111111111';
    final now = DateTime.now().toIso8601String();
    await db.insert('daily_recap', {
      'id': recapId,
      'tanggal': '2026-11-30',
      'status': 'open',
      'created_at': now,
      'updated_at': now,
      'is_synced': 0,
    });

    // 1. Wallet tak dikenal ditolak & order TIDAK tersimpan (atomik)
    final badOrder = DailyOrder(
      dailyRecapId: recapId,
      urutan: 1,
      platform: 'Unknown',
      income: 20000,
      walletType: 'dompet_gaib',
    );
    await expectLater(
      () => recapService.upsertOrder(badOrder),
      throwsA(isA<StateError>()),
    );
    final ordersAfterBad = await db.query('daily_order');
    expect(ordersAfterBad, isEmpty);

    // 2. Order lengkap dengan income, deduct_cash_app, cust_pay, cust_change, top-up
    const orderId = '22222222-2222-4222-8222-222222222222';
    final goodOrder = DailyOrder(
      id: null,
      dailyRecapId: recapId,
      urutan: 1,
      platform: 'ShopeeFood',
      income: 15000,
      deductCashApp: 5000,
      custPay: 20000,
      custChange: 2000,
      saldoTopUp: 10000,
      walletType: 'shopeefood',
      topupSource: 'cash',
    );
    await recapService.upsertOrder(goodOrder);

    final savedOrders = await db.query('daily_order');
    expect(savedOrders.length, 1);
    final actualOrderId = savedOrders.first['id'] as String;
    expect(actualOrderId, isNot(equals(orderId)));

    // Cek saldo ShopeeFood: 50.000 + 15.000 (income) - 5.000 (deduct) + 10.000 (topup) = 70.000
    // Cek saldo Tunai: 10.000 + 20.000 (cust_pay) - 2.000 (cust_change) - 10.000 (topup out) = 18.000
    final balsAfterOrder = await ledgerService.getAccountBalances();
    final sfBal = balsAfterOrder.firstWhere((b) => b.accountId == accShopee.id).balance;
    final cashBal = balsAfterOrder.firstWhere((b) => b.accountId == accCash.id).balance;
    expect(sfBal, 70000);
    expect(cashBal, 18000);

    // 3. Hapus order -> transaksi ledger tertaut ikut soft-delete & saldo kembali utuh
    await recapService.deleteOrder(actualOrderId);
    final balsAfterDelete = await ledgerService.getAccountBalances();
    expect(balsAfterDelete.firstWhere((b) => b.accountId == accShopee.id).balance, 50000);
    expect(balsAfterDelete.firstWhere((b) => b.accountId == accCash.id).balance, 10000);

    // 4. Tip & Insentif ojol masuk ledger
    await recapService.saveExtra(
      recapId,
      tip: 5000,
      insentif: 25000,
      tipWalletType: 'cash',
      insentifWalletType: 'shopeefood',
    );
    final balsAfterExtra = await ledgerService.getAccountBalances();
    expect(balsAfterExtra.firstWhere((b) => b.accountId == accCash.id).balance, 15000);
    expect(balsAfterExtra.firstWhere((b) => b.accountId == accShopee.id).balance, 75000);
  });

  test('Poin G: Transaksi bertanggal sebelum opening_date tidak dihitung di v_account_balance',
      () async {
    // opening_date accBcaUtama = 2026-11-29, opening_balance = 6104
    await ledgerService.addTransaction(LedgerTransaction.create(
      tanggal: DateTime(2026, 11, 20), // SEBELUM opening_date
      kind: 'income',
      amount: 999000,
      accountId: accBcaUtama.id,
      activity: 'kanvasing',
      category: 'Gaji pokok',
    ));
    await ledgerService.addTransaction(LedgerTransaction.create(
      tanggal: DateTime(2026, 11, 30), // SESUDAH opening_date
      kind: 'income',
      amount: 100000,
      accountId: accBcaUtama.id,
      activity: 'kanvasing',
      category: 'Insentif sales',
    ));

    final balances = await ledgerService.getAccountBalances();
    final bcaBal = balances.firstWhere((b) => b.accountId == accBcaUtama.id).balance;
    expect(bcaBal, 6104 + 100000);
  });

  test('Poin I & J & H: Laporan/Dashboard baca Ledger, Hasil Kerja deteksi Gapok by kategori, KM tidak negatif, pool tidak ubah angka',
      () async {
    // 1. Gaji pokok dicatat dengan activity='pribadi' & category='Gapok' (kasus nyata 30 Nov)
    final txGapok = LedgerTransaction.create(
      tanggal: DateTime(2026, 11, 30),
      kind: 'income',
      amount: 3961848,
      accountId: accBcaUtama.id,
      activity: 'pribadi',
      category: 'Gapok',
      note: 'gapok + booster Oct 26',
    );
    await ledgerService.addTransaction(txGapok);

    // 2. BBM Rp 50.000
    final aerox = Vehicle.create(name: 'Aerox', odoInitial: 1700);
    await ledgerService.saveVehicle(aerox);
    await ledgerService.addTransaction(LedgerTransaction.create(
      tanggal: DateTime(2026, 11, 30),
      kind: 'expense',
      amount: 50000,
      accountId: accCash.id,
      activity: 'kendaraan',
      category: 'BBM',
      vehicleId: aerox.id,
    ));

    // 3. Transfer ATM & Pembayaran hutang -> keduanya TIDAK boleh masuk Hasil Kerja
    await ledgerService.addTransaction(LedgerTransaction.create(
      tanggal: DateTime(2026, 11, 30),
      kind: 'transfer',
      amount: 200000,
      accountId: accBcaUtama.id,
      toAccountId: accCash.id,
      pool: 'utama',
      toPool: 'utama',
    ));
    await ledgerService.addTransaction(LedgerTransaction.create(
      tanggal: DateTime(2026, 11, 30),
      kind: 'expense',
      amount: 300000,
      accountId: accBcaUtama.id,
      activity: 'pribadi',
      category: 'Pembayaran hutang',
    ));

    // 4. Log odometer dengan hari berikutnya odo_end = 0 (bug lama -1818 km)
    await ledgerService.saveVehicleLog(VehicleLog.create(
      vehicleId: aerox.id,
      tanggal: DateTime(2026, 11, 29),
      odoEnd: 1818,
    ));
    await ledgerService.saveVehicleLog(VehicleLog.create(
      vehicleId: aerox.id,
      tanggal: DateTime(2026, 11, 30),
      odoEnd: 0, // Belum diisi -> HARUS diabaikan, bukan jadi -1818!
    ));
    await db.insert('fuel_fillings', FuelFilling(
      id: '33333333-3333-4333-8333-333333333333',
      dailyRecapId: '',
      tanggal: DateTime(2026, 11, 30),
      liter: 4.5,
      hargaPerLiter: 10000,
      totalBiaya: 45000,
      vehicleId: aerox.id,
      createdAt: DateTime.now(),
    ).toInsertMap());

    final report = await reportService.getPeriodReport(
      DateTime(2026, 11, 1),
      DateTime(2026, 11, 30),
    );

    // Poin I: Laporan baca ledger (bukan Rp 0!) & kendaraan tidak pernah negatif
    expect(report.totalIncome, 3961848);
    expect(report.totalExpense, 50000); // Pembayaran hutang & transfer dikecualikan
    expect(report.netEarning, 3961848 - 50000);
    expect(report.totalKm, greaterThanOrEqualTo(0));
    expect(report.totalKm, closeTo(118.0, 0.01)); // 1818 - 1700, bukan -1818!
    expect(report.totalLiter, closeTo(4.5, 0.01));

    // Poin J: Hasil Kerja menghitung Gapok meski activity='pribadi'
    expect(report.workResult.gajiPokok, 3961848);
    expect(report.workResult.biayaKendaraan, 50000);
    expect(report.workResult.hasilKerjaBersih, 3961848 - 50000);

    // Poin H: Mengubah pool di DB tidak mengubah angka apa pun
    await db.update('transactions', {'pool': 'tambahan'}, where: 'id = ?', whereArgs: [txGapok.id]);
    final reportAfterPoolChange = await reportService.getPeriodReport(
      DateTime(2026, 11, 1),
      DateTime(2026, 11, 30),
    );
    expect(reportAfterPoolChange.totalIncome, report.totalIncome);
    expect(reportAfterPoolChange.workResult.hasilKerjaBersih,
        report.workResult.hasilKerjaBersih);
  });

  test('Poin K: Target CB150R membaca saldo dompet tertaut pilihan pemilik dikurangi baseline',
      () async {
    final gNoLink = Goal.create(
      name: 'Target Tanpa Dompet',
      type: GoalType.savings,
      targetAmount: 5000000,
    );
    await goalService.saveGoal(gNoLink, []);

    final gCb150r = Goal(
      id: '44444444-4444-4444-8444-444444444444',
      name: 'Ambil Motor CB150R',
      type: GoalType.savings,
      targetAmount: 5000000,
      startAmount: 50000, // Baseline
      startDate: DateTime(2026, 11, 29),
      targetDate: DateTime(2027, 2, 28),
      showOnHome: true,
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
    );
    // Pemilik bebas memilih Seabank (250.000) + BCA Utama (6.104)
    await goalService.saveGoal(gCb150r, [accSeabank.id, accBcaUtama.id]);

    final goals = await goalService.getGoals();
    final loadedNoLink = goals.firstWhere((g) => g.id == gNoLink.id);
    final loadedCb = goals.firstWhere((g) => g.id == gCb150r.id);

    expect(loadedNoLink.linkedAccountIds, isEmpty);
    expect(loadedNoLink.currentAmount, 0);

    expect(loadedCb.linkedAccountIds.length, 2);
    // (250.000 + 6.104) - baseline 50.000 = 206.104
    expect(loadedCb.currentAmount, 250000 + 6104 - 50000);
  });
}
