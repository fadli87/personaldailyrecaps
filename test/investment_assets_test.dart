import 'package:flutter_test/flutter_test.dart';
import 'package:sf_daily_recap/logic/ledger_math.dart';
import 'package:sf_daily_recap/models/account.dart';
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
  late InvestmentService investmentService;
  late Account cashWallet;
  late Account bcaWallet;
  late Account emasAsset;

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

    ledgerService = LedgerService();
    investmentService = InvestmentService(ledgerService: ledgerService);

    await db.delete('goal_accounts');
    await db.delete('goals');
    await db.delete('accounts');

    cashWallet = Account.create(
      name: 'Tunai',
      kind: 'cash',
      walletKey: 'cash',
      openingBalance: 1000000,
    );
    bcaWallet = Account.create(
      name: 'BCA Utama',
      kind: 'bank',
      walletKey: 'bca_utama',
      openingBalance: 5000000,
    );
    emasAsset = Account.create(
      name: 'Emas Antam',
      kind: 'investasi',
      subtype: 'Emas',
      platform: 'Pegadaian',
      quantity: 1.0,
      unit: 'gram',
      openingBalance: 0,
    );
    await ledgerService.saveAccount(cashWallet);
    await ledgerService.saveAccount(bcaWallet);
    await ledgerService.saveAccount(emasAsset);
  });

  tearDown(() async {
    LocalDb.setMockDatabase(null);
    await db.close();
  });

  test('Poin T: beli/top up menaikkan modal, menurunkan dompet, tanpa mengubah Hasil Kerja',
      () async {
    await investmentService.buyInvestment(
      fromWalletId: cashWallet.id,
      assetId: emasAsset.id,
      amount: 500000,
      tanggal: DateTime(2026, 12, 10),
    );

    final portfolio = await investmentService.getPortfolioSummary();
    final item = portfolio.items.firstWhere((e) => e.account.id == emasAsset.id);
    expect(item.modal, 500000);

    final nw = await investmentService.getNetWorthSummary();
    expect(nw.totalLiquidity, 5500000); // 500rb cash + 5jt bca (investasi tidak masuk likuiditas)
    expect(nw.totalAssetMarketValue, 500000);
    expect(nw.netWorth, 6000000);

    final txs = await ledgerService.getTransactions();
    final workResult = computeWorkResult(
      txs
          .map((t) => LedgerTx(
                kind: t.kind,
                amount: t.amount,
                activity: t.activity,
                category: t.category,
                status: t.status,
              ))
          .toList(),
    );
    expect(workResult.hasilKerjaBersih, 0);
  });

  test('Poin T: jual untung mengurangi modal proporsional & mencatat Hasil investasi (tidak masuk Hasil Kerja)',
      () async {
    await investmentService.buyInvestment(
      fromWalletId: bcaWallet.id,
      assetId: emasAsset.id,
      amount: 1000000,
      tanggal: DateTime(2026, 12, 1),
    );
    await investmentService.upsertValuation(
      accountId: emasAsset.id,
      date: DateTime(2026, 12, 10),
      value: 1200000,
    );

    final res = await investmentService.sellInvestment(
      assetId: emasAsset.id,
      toWalletId: bcaWallet.id,
      sellAmount: 600000,
      tanggal: DateTime(2026, 12, 10),
    );

    expect(res.modalReduced, 500000);
    expect(res.gainOrLoss, 100000);

    final portfolio = await investmentService.getPortfolioSummary();
    final item = portfolio.items.firstWhere((e) => e.account.id == emasAsset.id);
    expect(item.modal, 500000);

    final balances = await ledgerService.getAccountBalances();
    final bcaBal = balances.firstWhere((b) => b.accountId == bcaWallet.id).balance;
    expect(bcaBal, 4600000); // 5jt - 1jt + 600rb

    final txs = await ledgerService.getTransactions();
    expect(
      txs.any((t) => t.kind == 'income' && t.category == kInvestmentIncomeCategory && t.amount == 100000),
      isTrue,
    );

    final workResult = computeWorkResult(
      txs
          .map((t) => LedgerTx(
                kind: t.kind,
                amount: t.amount,
                activity: t.activity,
                category: t.category,
                status: t.status,
              ))
          .toList(),
    );
    expect(workResult.totalPemasukanKerja, 0);
  });

  test('Poin T: jual rugi mengurangi modal proporsional & mencatat Biaya investasi (tidak masuk Hasil Kerja)',
      () async {
    await investmentService.buyInvestment(
      fromWalletId: bcaWallet.id,
      assetId: emasAsset.id,
      amount: 1000000,
      tanggal: DateTime(2026, 12, 1),
    );
    await investmentService.upsertValuation(
      accountId: emasAsset.id,
      date: DateTime(2026, 12, 10),
      value: 800000,
    );

    final res = await investmentService.sellInvestment(
      assetId: emasAsset.id,
      toWalletId: bcaWallet.id,
      sellAmount: 400000,
      tanggal: DateTime(2026, 12, 10),
    );

    expect(res.modalReduced, 500000);
    expect(res.gainOrLoss, -100000);

    final portfolio = await investmentService.getPortfolioSummary();
    final item = portfolio.items.firstWhere((e) => e.account.id == emasAsset.id);
    expect(item.modal, 500000);

    final balances = await ledgerService.getAccountBalances();
    final bcaBal = balances.firstWhere((b) => b.accountId == bcaWallet.id).balance;
    expect(bcaBal, 4400000); // 5jt - 1jt + 400rb

    final txs = await ledgerService.getTransactions();
    final workResult = computeWorkResult(
      txs
          .map((t) => LedgerTx(
                kind: t.kind,
                amount: t.amount,
                activity: t.activity,
                category: t.category,
                status: t.status,
              ))
          .toList(),
    );
    expect(workResult.biayaKendaraan, 0);
    expect(workResult.hasilKerjaBersih, 0);
  });

  test('Poin T: update nilai pasar dua kali di tanggal sama ter-upsert, Net Worth berubah, Cash tetap',
      () async {
    await investmentService.buyInvestment(
      fromWalletId: cashWallet.id,
      assetId: emasAsset.id,
      amount: 500000,
      tanggal: DateTime(2026, 12, 10),
    );

    await investmentService.upsertValuation(
      accountId: emasAsset.id,
      date: DateTime(2026, 12, 10),
      value: 550000,
      quantity: 0.5,
      unitPrice: 1100000,
    );
    await investmentService.upsertValuation(
      accountId: emasAsset.id,
      date: DateTime(2026, 12, 10),
      value: 600000,
      quantity: 0.5,
      unitPrice: 1200000,
    );

    final vals = await investmentService.getValuations(emasAsset.id);
    expect(vals.length, 1);
    expect(vals.first.value, 600000);

    final nw = await investmentService.getNetWorthSummary();
    expect(nw.totalLiquidity, 5500000); // Cash (500rb) + BCA (5jt) tetap
    expect(nw.totalAssetMarketValue, 600000);
    expect(nw.netWorth, 6100000);

    // Pastikan SyncService push asset_valuations mengirim onConflict = 'account_id,date'
    String? receivedOnConflict;
    final failures = await SyncService.pushTableWithAdapter(
      db,
      'asset_valuations',
      (table, data, onConflict) async {
        receivedOnConflict = onConflict;
      },
    );
    expect(failures, 0);
    expect(receivedOnConflict, 'account_id,date');
  });

  test('Poin U: deteksi tanggal sebelum opening_date, Transfer tanpa kategori, dan tolak quantity tanpa unit',
      () async {
    expect(
      isDateBeforeOpeningDate(DateTime(2026, 12, 9), DateTime(2026, 12, 10)),
      isTrue,
    );
    expect(
      isDateBeforeOpeningDate(DateTime(2026, 12, 10), DateTime(2026, 12, 10)),
      isFalse,
    );
    expect(CategoryGroups.groupsForKind('transfer'), isEmpty);

    final noUnitAsset = Account.create(
      name: 'Reksa Dana Tanpa Unit',
      kind: 'investasi',
      subtype: 'Reksadana',
    );
    await ledgerService.saveAccount(noUnitAsset);

    expect(
      () => investmentService.buyInvestment(
        fromWalletId: cashWallet.id,
        assetId: noUnitAsset.id,
        amount: 100000,
        tanggal: DateTime(2026, 12, 10),
        addQuantity: 10.0,
      ),
      throwsArgumentError,
    );
  });

  test('Poin X: validasi aset berbasis unit, konsistensi jenis/gram, dan deteksi nilai > 10x / < 0.1x modal',
      () {
    expect(InvestmentService.isUnitBasedAsset(emasAsset), isTrue);
    final deposito = Account.create(
      name: 'Deposito',
      kind: 'investasi',
      subtype: 'Deposito',
    );
    expect(InvestmentService.isUnitBasedAsset(deposito), isFalse);

    // Kasus Treasury: unit gram tidak boleh dipasangkan dengan P2P Lending
    expect(
      InvestmentService.isSubtypeUnitConsistent(
          subtype: 'P2P Lending', unit: 'gram'),
      isFalse,
    );
    expect(
      InvestmentService.isSubtypeUnitConsistent(subtype: 'Emas', unit: 'gram'),
      isTrue,
    );
    expect(
      InvestmentService.isSubtypeUnitConsistent(
          subtype: 'Logam Mulia', unit: 'gram'),
      isTrue,
    );

    // Kasus Treasury: 2.203.365 vs modal 3.791 -> > 10x modal (butuh konfirmasi)
    final highAnomaly = InvestmentService.checkValuationAnomaly(
      modal: 3791,
      newMarketValue: 2203365,
    );
    expect(highAnomaly.needsConfirmation, isTrue);
    expect(highAnomaly.ratio, greaterThan(10));

    // < 0.1x modal juga butuh konfirmasi
    final lowAnomaly = InvestmentService.checkValuationAnomaly(
      modal: 1000000,
      newMarketValue: 50000,
    );
    expect(lowAnomaly.needsConfirmation, isTrue);

    // Nilai wajar (1.2x modal) tidak memicu konfirmasi
    final normal = InvestmentService.checkValuationAnomaly(
      modal: 1000000,
      newMarketValue: 1200000,
    );
    expect(normal.needsConfirmation, isFalse);
  });
}
