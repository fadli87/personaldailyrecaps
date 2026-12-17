import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sf_daily_recap/logic/ledger_math.dart';
import 'package:sf_daily_recap/models/account.dart';
import 'package:sf_daily_recap/models/cash_audit.dart';
import 'package:sf_daily_recap/models/ledger_transaction.dart';
import 'package:sf_daily_recap/models/wallet_keys.dart';
import 'package:sf_daily_recap/providers/finance_providers.dart';
import 'package:sf_daily_recap/providers/task_providers.dart';
import 'package:sf_daily_recap/screens/home_screen.dart';
import 'package:sf_daily_recap/services/cash_audit_service.dart';
import 'package:sf_daily_recap/services/category_service.dart';
import 'package:sf_daily_recap/services/finance_report_service.dart';
import 'package:sf_daily_recap/services/investment_service.dart';
import 'package:sf_daily_recap/services/ledger_schema.dart';
import 'package:sf_daily_recap/services/ledger_service.dart';
import 'package:sf_daily_recap/services/local_db.dart';
import 'package:sf_daily_recap/services/sync_service.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late Database db;
  late LedgerService ledgerService;
  late CategoryService categoryService;
  late FinanceReportService reportService;
  late CashAuditService cashAuditService;

  late Account accGrabTunai;
  late Account accCash;
  late Account accShopee;
  late Account accBcaUtama;

  setUpAll(() async {
    await initializeDateFormatting('id_ID', null);
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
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
    categoryService = CategoryService();
    reportService = FinanceReportService(
      ledgerService: ledgerService,
      categoryService: categoryService,
    );
    cashAuditService = CashAuditService();

    // Grab Tunai dibuat lebih awal untuk memastikan Audit Kas tidak salah memilih Grab Tunai
    accGrabTunai = Account.create(
      name: 'Grab Tunai',
      kind: 'ewallet',
      walletKey: WalletKeys.grabTunai,
      openingBalance: 1033,
      sortOrder: 1,
    );
    accCash = Account.create(
      name: 'Tunai',
      kind: 'cash',
      walletKey: WalletKeys.cash,
      openingBalance: 100000,
      sortOrder: 2,
    );
    accShopee = Account.create(
      name: 'ShopeeFood (ShopeePay)',
      kind: 'ewallet',
      walletKey: WalletKeys.shopeefood,
      openingBalance: 10000,
      sortOrder: 3,
    );
    accBcaUtama = Account.create(
      name: 'BCA Utama',
      kind: 'bank',
      walletKey: WalletKeys.bcaUtama,
      openingBalance: 500000,
      sortOrder: 4,
    );

    for (final a in [accGrabTunai, accCash, accShopee, accBcaUtama]) {
      await ledgerService.saveAccount(a);
    }
  });

  tearDown(() async {
    LocalDb.setMockDatabase(null);
    await db.close();
  });

  test(
      '8a: Hasil Kerja = kategori kerja (termasuk gaji pokok, ojol, kustom) - biaya kendaraan; kecualikan Selisih kas, Pembayaran hutang, transfer',
      () async {
    await categoryService.addCustomCategory(
      group: CategoryGroups.pemasukanKerja,
      name: 'Bonus Target',
    );
    await categoryService.addCustomCategory(
      group: CategoryGroups.biayaKendaraan,
      name: 'Cuci Motor',
    );

    final day = DateTime(2026, 12, 1);

    // Gaji pokok (bahkan jika activity 'pribadi', kategori yang menentukan!)
    await ledgerService.addTransaction(LedgerTransaction.create(
      tanggal: day,
      kind: 'income',
      amount: 3961848,
      accountId: accBcaUtama.id,
      activity: 'pribadi',
      category: 'Gaji pokok',
    ));
    // Insentif sales
    await ledgerService.addTransaction(LedgerTransaction.create(
      tanggal: day,
      kind: 'income',
      amount: 500000,
      accountId: accBcaUtama.id,
      activity: 'kanvasing',
      category: 'Insentif sales',
    ));
    // Ojol ShopeeFood + Ojol Grab + Tip ojol
    await ledgerService.addTransaction(LedgerTransaction.create(
      tanggal: day,
      kind: 'income',
      amount: 85000,
      accountId: accShopee.id,
      activity: 'ojol',
      category: 'Ojol ShopeeFood',
    ));
    await ledgerService.addTransaction(LedgerTransaction.create(
      tanggal: day,
      kind: 'income',
      amount: 65000,
      accountId: accGrabTunai.id,
      activity: 'ojol',
      category: 'Ojol Grab',
    ));
    await ledgerService.addTransaction(LedgerTransaction.create(
      tanggal: day,
      kind: 'income',
      amount: 15000,
      accountId: accCash.id,
      activity: 'ojol',
      category: 'Tip ojol',
    ));
    // Kategori kerja kustom
    await ledgerService.addTransaction(LedgerTransaction.create(
      tanggal: day,
      kind: 'income',
      amount: 200000,
      accountId: accBcaUtama.id,
      activity: 'kanvasing',
      category: 'Bonus Target',
    ));

    // Biaya kendaraan: BBM + Parkir/Tol + kategori kustom Cuci Motor
    await ledgerService.addTransaction(LedgerTransaction.create(
      tanggal: day,
      kind: 'expense',
      amount: 50000,
      accountId: accCash.id,
      activity: 'kendaraan',
      category: 'BBM',
    ));
    await ledgerService.addTransaction(LedgerTransaction.create(
      tanggal: day,
      kind: 'expense',
      amount: 10000,
      accountId: accCash.id,
      activity: 'pribadi', // kategori tetap mendeteksi biaya kendaraan!
      category: 'Parkir/Tol',
    ));
    await ledgerService.addTransaction(LedgerTransaction.create(
      tanggal: day,
      kind: 'expense',
      amount: 25000,
      accountId: accCash.id,
      activity: 'kendaraan',
      category: 'Cuci Motor',
    ));

    // Yang HARUS DIKECUALIKAN dari Hasil Kerja:
    // - Selisih kas
    await ledgerService.addTransaction(LedgerTransaction.create(
      tanggal: day,
      kind: 'income',
      amount: 12000,
      accountId: accCash.id,
      activity: 'pribadi',
      category: kCashDiffCategory,
    ));
    // - Pembayaran hutang
    await ledgerService.addTransaction(LedgerTransaction.create(
      tanggal: day,
      kind: 'expense',
      amount: 300000,
      accountId: accBcaUtama.id,
      activity: 'pribadi',
      category: kDebtPaymentCategory,
    ));
    // - Belanja pribadi
    await ledgerService.addTransaction(LedgerTransaction.create(
      tanggal: day,
      kind: 'expense',
      amount: 75000,
      accountId: accCash.id,
      activity: 'pribadi',
      category: 'Makan',
    ));
    // - Transfer antar dompet (meski dicoba dengan activity 'kendaraan')
    await ledgerService.addTransaction(LedgerTransaction.create(
      tanggal: day,
      kind: 'transfer',
      amount: 250000,
      accountId: accBcaUtama.id,
      toAccountId: accCash.id,
      toPool: 'utama',
      activity: 'kendaraan',
    ));

    final summary = await reportService.getMonthSummary(DateTime(2026, 12, 1));
    expect(summary.workResult.gajiPokok, 3961848);
    expect(summary.workResult.insentifSales, 500000);
    expect(summary.workResult.penghasilanOjol, 85000 + 65000 + 15000);
    expect(summary.workResult.pemasukanKerjaLain, 200000);
    expect(summary.workResult.totalPemasukanKerja,
        3961848 + 500000 + 165000 + 200000);
    expect(summary.workResult.biayaKendaraan, 50000 + 10000 + 25000);
    expect(summary.workResult.hasilKerjaBersih,
        (3961848 + 500000 + 165000 + 200000) - 85000);
  });

  testWidgets('8b: Navigasi utama memakai Audit Kas, tidak ada layar Rekap Harian/ojol harian',
      (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dashboardLedgerProvider.overrideWith((ref) async {
            final empty = LedgerPeriodReport(
              startDate: DateTime(2026, 12, 1),
              endDate: DateTime(2026, 12, 31),
              totalIncome: 0,
              totalExpense: 0,
              workResult: const WorkResultSummary(
                gajiPokok: 0,
                insentifSales: 0,
                penghasilanOjol: 0,
                biayaKendaraan: 0,
              ),
              totalKm: 0,
              totalLiter: 0,
              efisiensiKmPerLiter: 0,
              incomeByCategory: const {},
              dailyPoints: const [],
            );
            return DashboardLedgerSnapshot(
              currentMonth: empty,
              previousMonth: empty,
              last7Days: empty,
            );
          }),
          accountBalancesProvider.overrideWith((ref) async => const []),
          serviceDueProvider.overrideWith((ref) async => const []),
          perVehicleTelemetry7DaysProvider
              .overrideWith((ref) async => const []),
          perVehicleTelemetryProvider
              .overrideWith((ref, _) async => const []),
          todayTaskSummaryProvider.overrideWith(
            (ref) async => (completed: 0, total: 0, overdueCount: 0),
          ),
          investmentPortfolioProvider.overrideWith(
            (ref) async => const InvestmentPortfolioSummary(
              items: [],
              totalModal: 0,
              totalMarketValue: 0,
            ),
          ),
          goalsProvider.overrideWith((ref) async => const []),
          syncStatusProvider.overrideWith(
            (ref) async => const SyncStatusSummary(
              pendingByTable: {},
              totalPending: 0,
              pendingDeletions: 0,
              failures: [],
              lastSuccessAt: null,
            ),
          ),
          cashWalletSnapshotProvider.overrideWith(
            (ref) async =>
                (accountId: accCash.id, name: 'Tunai', balance: 100000),
          ),
          cashAuditsProvider.overrideWith((ref) async => const <CashAudit>[]),
        ],
        child: const MaterialApp(home: HomeScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // BottomNavigationBar menampilkan 'Audit Kas', bukan 'Rekap Harian'
    expect(find.text('Audit Kas'), findsOneWidget);
    expect(find.text('Rekap Harian'), findsNothing);
    expect(find.text('Rekap Hari Ini'), findsNothing);

    // Pindah ke tab Audit Kas (tab index 1)
    await tester.tap(find.text('Audit Kas'));
    await tester.pumpAndSettle();

    expect(find.text('Hitung Pecahan Uang'), findsOneWidget);
    expect(find.text('Rekap Hari Ini'), findsNothing);
  });

  test(
      '8c: Audit Kas selisih (kurang & lebih) membuat 1 transaksi Selisih kas, menyamakan saldo Tunai ledger tanpa menimpa opening_balance',
      () async {
    // Saldo Tunai awal = 100.000 (opening_balance). Tambah transaksi BBM -20.000 -> ledger = 80.000
    await ledgerService.addTransaction(LedgerTransaction.create(
      tanggal: DateTime(2026, 12, 1),
      kind: 'expense',
      amount: 20000,
      accountId: accCash.id,
      activity: 'kendaraan',
      category: 'BBM',
    ));

    // Pastikan saldo ledger Tunai = 80.000 (bukan Grab Tunai 1.033)
    final before = await cashAuditService.getCashWalletSnapshot();
    expect(before?.accountId, accCash.id);
    expect(before?.balance, 80000);

    // Kasus 1: Fisik 75.000 (kurang 5.000)
    final auditDeficit = await cashAuditService.saveAudit(
      counts: const {50000: 1, 20000: 1, 5000: 1},
      tanggal: DateTime(2026, 12, 1),
      note: 'Lupa catat parkir',
      triggerSync: false,
    );

    expect(auditDeficit.status, 'adjusted');
    expect(auditDeficit.physicalTotal, 75000);
    expect(auditDeficit.ledgerTotal, 80000);
    expect(auditDeficit.diff, -5000);
    expect(auditDeficit.transactionId, isNotNull);

    // Saldo Tunai ledger sekarang harus persis sama dengan fisik (75.000)
    final afterDeficit = await cashAuditService.getCashWalletSnapshot();
    expect(afterDeficit?.balance, 75000);

    // opening_balance Tunai TIDAK BOLEH berubah (tetap 100.000)
    final accRow = (await db.query(
      'accounts',
      where: 'id = ?',
      whereArgs: [accCash.id],
    ))
        .first;
    expect(accRow['opening_balance'], 100000);

    // Verifikasi transaksi Selisih kas tercatat benar
    final diffTxRows = await db.query(
      'transactions',
      where: 'id = ?',
      whereArgs: [auditDeficit.transactionId],
    );
    expect(diffTxRows.length, 1);
    expect(diffTxRows.first['kind'], 'expense');
    expect(diffTxRows.first['amount'], 5000);
    expect(diffTxRows.first['category'], kCashDiffCategory);
    expect(diffTxRows.first['account_id'], accCash.id);

    // Kasus 2: Fisik 90.000 (lebih 15.000 dari saldo ledger 75.000)
    final auditSurplus = await cashAuditService.saveAudit(
      counts: const {50000: 1, 20000: 2},
      tanggal: DateTime(2026, 12, 1),
      note: 'Uang kembalian ketemu',
      triggerSync: false,
    );

    expect(auditSurplus.status, 'adjusted');
    expect(auditSurplus.diff, 15000);
    expect(auditSurplus.transactionId, isNotNull);

    final afterSurplus = await cashAuditService.getCashWalletSnapshot();
    expect(afterSurplus?.balance, 90000);

    // Total transaksi di ledger = 1 (BBM) + 2 (Selisih kas) = 3; riwayat audit = 2
    final allTxs = await ledgerService.getTransactions();
    expect(allTxs.length, 3);
    final history = await cashAuditService.getAuditHistory();
    expect(history.length, 2);
  });

  test('8d: Audit Kas cocok (diff == 0) menyimpan riwayat tanpa membuat transaksi ledger',
      () async {
    // Saldo Tunai = 100.000; fisik = 100.000 (1 lembar 100rb)
    final beforeTxs = await ledgerService.getTransactions();
    expect(beforeTxs, isEmpty);

    final audit = await cashAuditService.saveAudit(
      counts: const {100000: 1},
      tanggal: DateTime(2026, 12, 1),
      note: 'Cocok pas',
      triggerSync: false,
    );

    expect(audit.status, 'matched');
    expect(audit.physicalTotal, 100000);
    expect(audit.ledgerTotal, 100000);
    expect(audit.diff, 0);
    expect(audit.transactionId, isNull);

    // Nol transaksi ledger dibuat
    final afterTxs = await ledgerService.getTransactions();
    expect(afterTxs, isEmpty);

    // Riwayat tetap tersimpan
    final history = await cashAuditService.getAuditHistory();
    expect(history.length, 1);
    expect(history.first.isMatched, isTrue);
  });

  test('8e: Pemasukan kategori Ojol ShopeeFood menaikkan saldo ShopeeFood dan masuk Hasil Kerja',
      () async {
    final day = DateTime(2026, 12, 1);
    await ledgerService.addTransaction(LedgerTransaction.create(
      tanggal: day,
      kind: 'income',
      amount: 125000,
      accountId: accShopee.id,
      activity: activityForCategoryGroup(
        kind: 'income',
        group: CategoryGroups.pemasukanKerja,
        category: 'Ojol ShopeeFood',
      ),
      category: 'Ojol ShopeeFood',
    ));

    final balances = await ledgerService.getAccountBalances();
    final sfBal =
        balances.firstWhere((b) => b.walletKey == WalletKeys.shopeefood);
    expect(sfBal.balance, 10000 + 125000);

    final report = await reportService.getPeriodReport(
      DateTime(2026, 12, 1),
      DateTime(2026, 12, 31),
    );
    expect(report.workResult.penghasilanOjol, 125000);
    expect(report.workResult.hasilKerjaBersih, 125000);
    expect(report.totalIncome, 125000);
  });

  test('8f: Dashboard dan Laporan membaca ledger saja (mengabaikan tabel daily_recap lama)',
      () async {
    // Masukkan baris legacy ke daily_recap dengan angka besar yang bertentangan
    await db.insert('daily_recap', {
      'id': 'legacy-recap-1',
      'tanggal': '2026-12-01',
      'cash_awal': 9999999,
      'saldo_awal_app': 8888888,
      'odo_start': 5000,
      'odo_end': 0, // jebakan odometer 0 yang dulu bikin negatif
      'status': 'closed',
      'created_at': '2026-12-01T08:00:00Z',
      'updated_at': '2026-12-01T08:00:00Z',
      'is_synced': 1,
    });

    // Masukkan 2 transaksi nyata di ledger
    await ledgerService.addTransaction(LedgerTransaction.create(
      tanggal: DateTime(2026, 12, 1),
      kind: 'income',
      amount: 400000,
      accountId: accBcaUtama.id,
      activity: 'kanvasing',
      category: 'Insentif sales',
    ));
    await ledgerService.addTransaction(LedgerTransaction.create(
      tanggal: DateTime(2026, 12, 1),
      kind: 'expense',
      amount: 45000,
      accountId: accCash.id,
      activity: 'kendaraan',
      category: 'BBM',
    ));

    final snapshot =
        await reportService.getDashboardSnapshot(DateTime(2026, 12, 1));
    final periodReport = await reportService.getPeriodReport(
      DateTime(2026, 12, 1),
      DateTime(2026, 12, 31),
    );

    // Dashboard & Laporan harus 100% mengikuti ledger (400.000 & 45.000), bukan daily_recap
    expect(snapshot.currentMonth.totalIncome, 400000);
    expect(snapshot.currentMonth.totalExpense, 45000);
    expect(snapshot.currentMonth.netEarning, 355000);
    expect(snapshot.last7Days.dailyPoints.length, 1);
    expect(snapshot.last7Days.dailyPoints.first.income, 400000);
    expect(snapshot.last7Days.dailyPoints.first.expense, 45000);

    expect(periodReport.totalIncome, 400000);
    expect(periodReport.totalExpense, 45000);
    expect(periodReport.netEarning, 355000);
    expect(periodReport.totalKm, greaterThanOrEqualTo(0));
    expect(periodReport.totalLiter, greaterThanOrEqualTo(0));

    // Data lama di daily_recap tetap utuh (tidak dihapus)
    final legacyRows = await db.query('daily_recap');
    expect(legacyRows.length, 1);
  });
}
