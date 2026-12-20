import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sf_daily_recap/models/account.dart';
import 'package:sf_daily_recap/services/investment_service.dart';
import 'package:sf_daily_recap/services/ledger_schema.dart';
import 'package:sf_daily_recap/services/ledger_service.dart';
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

  Future<({String walletId, String assetId})> seedWalletAndGold() async {
    final ledger = LedgerService();
    const walletId = 'wallet-sf-1';
    const assetId = 'asset-gold-1';
    final now = DateTime(2026, 12, 1);

    await ledger.saveAccount(Account(
      id: walletId,
      name: 'ShopeeFood',
      kind: 'ewallet',
      openingBalance: 20000,
      openingDate: now,
      createdAt: now,
      updatedAt: now,
    ));

    await ledger.saveAccount(Account(
      id: assetId,
      name: 'Emas Treasury',
      kind: 'investasi',
      subtype: 'Emas',
      platform: 'Treasury',
      unit: 'gram',
      quantity: 0.0,
      openingBalance: 0,
      openingDate: now,
      createdAt: now,
      updatedAt: now,
    ));

    return (walletId: walletId, assetId: assetId);
  }

  test('Poin Z: Beli investasi mengurangi saldo dompet & menambah unit tepat',
      () async {
    final seeded = await seedWalletAndGold();
    final ledger = LedgerService();
    final service = InvestmentService(ledgerService: ledger);

    await service.buyInvestment(
      fromWalletId: seeded.walletId,
      assetId: seeded.assetId,
      amount: 3791,
      tanggal: DateTime(2026, 12, 15),
      addQuantity: 0.0017,
    );

    final balances = await ledger.getAccountBalances();
    final walletBal =
        balances.firstWhere((b) => b.accountId == seeded.walletId).balance;
    final assetBal =
        balances.firstWhere((b) => b.accountId == seeded.assetId).balance;

    expect(walletBal, 16209);
    expect(assetBal, 3791);

    final portfolio = await service.getPortfolioSummary();
    final gold =
        portfolio.items.firstWhere((e) => e.account.id == seeded.assetId);
    expect(gold.account.quantity, closeTo(0.0017, 1e-9));
  });

  test('Poin Z: Perbarui harga 2x di hari yang sama menimpa baris yang sama',
      () async {
    final seeded = await seedWalletAndGold();
    final service = InvestmentService();

    await service.buyInvestment(
      fromWalletId: seeded.walletId,
      assetId: seeded.assetId,
      amount: 10000,
      tanggal: DateTime(2026, 12, 15),
      addQuantity: 0.005,
    );

    final today = DateTime(2026, 12, 17);
    await service.upsertValuation(
      accountId: seeded.assetId,
      date: today,
      value: 11000,
      quantity: 0.005,
      unitPrice: 2200000,
    );
    await service.upsertValuation(
      accountId: seeded.assetId,
      date: today,
      value: 12000,
      quantity: 0.005,
      unitPrice: 2400000,
    );

    final vals = await service.getValuations(seeded.assetId);
    expect(vals.length, 1);
    expect(vals.first.value, 12000);
    expect(vals.first.unitPrice, 2400000);
  });

  test('Poin Z: Jual proporsional & Koreksi Data tidak mengubah saldo dompet',
      () async {
    final seeded = await seedWalletAndGold();
    final ledger = LedgerService();
    final service = InvestmentService(ledgerService: ledger);

    await service.buyInvestment(
      fromWalletId: seeded.walletId,
      assetId: seeded.assetId,
      amount: 10000,
      tanggal: DateTime(2026, 12, 15),
      addQuantity: 0.01,
    );
    await service.upsertValuation(
      accountId: seeded.assetId,
      date: DateTime(2026, 12, 16),
      value: 15000,
      quantity: 0.01,
      unitPrice: 1500000,
    );

    // Jual separuh (7500 dari 15000 -> modal berkurang 5000, hasil investasi 2500)
    final res = await service.sellInvestment(
      assetId: seeded.assetId,
      toWalletId: seeded.walletId,
      sellAmount: 7500,
      tanggal: DateTime(2026, 12, 17),
      sellQuantity: 0.005,
    );
    expect(res.modalReduced, 5000);
    expect(res.gainOrLoss, 2500);

    final balBeforeCorrection = (await ledger.getAccountBalances())
        .firstWhere((b) => b.accountId == seeded.walletId)
        .balance;
    expect(balBeforeCorrection, 20000 - 10000 + 7500);

    // Koreksi data aset tidak mengubah saldo dompet
    await service.correctAssetData(
      assetId: seeded.assetId,
      name: 'Emas Treasury Revisi',
      subtype: 'Emas',
      platform: 'Treasury',
      quantity: 0.006,
      openingBalance: 1000,
      reason: 'Perbaiki nama & jumlah unit awal',
    );

    final balAfterCorrection = (await ledger.getAccountBalances())
        .firstWhere((b) => b.accountId == seeded.walletId)
        .balance;
    expect(balAfterCorrection, balBeforeCorrection);

    final history = await service.getAssetHistory(seeded.assetId);
    expect(
      history.any((h) => h.kind == InvestmentHistoryKind.correction),
      isTrue,
    );

    // Soft delete item riwayat (valuasi)
    final valItem = history
        .firstWhere((h) => h.kind == InvestmentHistoryKind.valuation);
    await service.softDeleteHistoryItem(valItem);
    final valsAfterDelete = await service.getValuations(seeded.assetId);
    expect(valsAfterDelete, isEmpty);
  });
}
