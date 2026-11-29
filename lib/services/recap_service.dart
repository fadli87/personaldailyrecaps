import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../models/daily_recap.dart';
import '../models/daily_order.dart';
import '../models/petty_cash_item.dart';
import '../models/saldo_mutation.dart';
import '../models/fuel_filling.dart';
import '../models/wallet_keys.dart';
import 'local_db.dart';
import 'sync_service.dart';

class RecapService {
  // ---------- Daily Recap ----------

  Future<List<DailyRecap>> getRecaps({int limit = 60}) async {
    final db = await LocalDb.instance.database;
    final data = await db.query(
      'daily_recap_summary',
      orderBy: 'tanggal DESC',
      limit: limit,
    );
    return data.map((e) => DailyRecap.fromSummaryMap(e)).toList();
  }

  Future<DailyRecap?> getRecapByDate(DateTime date) async {
    final dateStr = date.toIso8601String().split('T').first;
    final db = await LocalDb.instance.database;
    final data = await db.query(
      'daily_recap_summary',
      where: 'tanggal = ?',
      whereArgs: [dateStr],
      limit: 1,
    );
    if (data.isEmpty) return null;
    return DailyRecap.fromSummaryMap(data.first);
  }

  /// Membuat rekap harian baru, mengembalikan id yang dibuat.
  Future<String> createRecap({
    required DateTime tanggal,
    required double cashAwal,
    required double saldoAwalApp,
    double saldoAwalGrabKredit = 0,
    double saldoAwalGrabTunai = 0,
    double saldoAwalGrabOvo = 0,
    double saldoAwalMandiri = 0,
    double saldoAwalBca = 0,
    double odoStart = 0,
    double odoEnd = 0,
    double fuelPricePerLiter = 10000,
    double kmlParameter = 45.5,
    String status = 'open',
    double saldoAkhirAppAktual = 0,
    double saldoAkhirGrabKreditAktual = 0,
    double saldoAkhirGrabTunaiAktual = 0,
    double saldoAkhirGrabOvoAktual = 0,
    double saldoAkhirMandiriAktual = 0,
    double saldoAkhirBcaAktual = 0,
    String? catatan,
  }) async {
    final id = const Uuid().v4();
    final db = await LocalDb.instance.database;
    final dateStr = tanggal.toIso8601String().split('T').first;
    final nowStr = DateTime.now().toIso8601String();

    await db.insert('daily_recap', {
      'id': id,
      'tanggal': dateStr,
      'cash_awal': cashAwal,
      'saldo_awal_app': saldoAwalApp,
      'saldo_awal_grab_kredit': saldoAwalGrabKredit,
      'saldo_awal_grab_tunai': saldoAwalGrabTunai,
      'saldo_awal_grab_ovo': saldoAwalGrabOvo,
      'saldo_awal_mandiri': saldoAwalMandiri,
      'saldo_awal_bca': saldoAwalBca,
      'odo_start': odoStart,
      'odo_end': odoEnd,
      'fuel_price_per_liter': fuelPricePerLiter,
      'kml_parameter': kmlParameter,
      'status': status,
      'saldo_akhir_app_aktual': saldoAkhirAppAktual,
      'saldo_akhir_grab_kredit_aktual': saldoAkhirGrabKreditAktual,
      'saldo_akhir_grab_tunai_aktual': saldoAkhirGrabTunaiAktual,
      'saldo_akhir_grab_ovo_aktual': saldoAkhirGrabOvoAktual,
      'saldo_akhir_mandiri_aktual': saldoAkhirMandiriAktual,
      'saldo_akhir_bca_aktual': saldoAkhirBcaAktual,
      'catatan': catatan,
      'created_at': nowStr,
      'updated_at': nowStr,
      'is_synced': 0,
    });

    _triggerSync();
    return id;
  }

  Future<void> updateRecapHeader({
    required String id,
    required double cashAwal,
    required double saldoAwalApp,
    double saldoAwalGrabKredit = 0,
    double saldoAwalGrabTunai = 0,
    double saldoAwalGrabOvo = 0,
    double saldoAwalMandiri = 0,
    double saldoAwalBca = 0,
    double odoStart = 0,
    double odoEnd = 0,
    double fuelPricePerLiter = 10000,
    double kmlParameter = 45.5,
    String status = 'open',
    double saldoAkhirAppAktual = 0,
    double saldoAkhirGrabKreditAktual = 0,
    double saldoAkhirGrabTunaiAktual = 0,
    double saldoAkhirGrabOvoAktual = 0,
    double saldoAkhirMandiriAktual = 0,
    double saldoAkhirBcaAktual = 0,
    String? catatan,
  }) async {
    final db = await LocalDb.instance.database;
    final nowStr = DateTime.now().toIso8601String();

    await db.update(
      'daily_recap',
      {
        'cash_awal': cashAwal,
        'saldo_awal_app': saldoAwalApp,
        'saldo_awal_grab_kredit': saldoAwalGrabKredit,
        'saldo_awal_grab_tunai': saldoAwalGrabTunai,
        'saldo_awal_grab_ovo': saldoAwalGrabOvo,
        'saldo_awal_mandiri': saldoAwalMandiri,
        'saldo_awal_bca': saldoAwalBca,
        'odo_start': odoStart,
        'odo_end': odoEnd,
        'fuel_price_per_liter': fuelPricePerLiter,
        'kml_parameter': kmlParameter,
        'status': status,
        'saldo_akhir_app_aktual': saldoAkhirAppAktual,
        'saldo_akhir_grab_kredit_aktual': saldoAkhirGrabKreditAktual,
        'saldo_akhir_grab_tunai_aktual': saldoAkhirGrabTunaiAktual,
        'saldo_akhir_grab_ovo_aktual': saldoAkhirGrabOvoAktual,
        'saldo_akhir_mandiri_aktual': saldoAkhirMandiriAktual,
        'saldo_akhir_bca_aktual': saldoAkhirBcaAktual,
        'catatan': catatan,
        'updated_at': nowStr,
        'is_synced': 0,
      },
      where: 'id = ?',
      whereArgs: [id],
    );

    _triggerSync();
  }

  Future<void> deleteRecap(String id) async {
    final db = await LocalDb.instance.database;

    // Tambah ke antrean penghapusan
    await db.insert('pending_deletions', {
      'table_name': 'daily_recap',
      'record_id': id,
    });

    await db.delete('daily_recap', where: 'id = ?', whereArgs: [id]);

    _triggerSync();
  }

  // ---------- Orders ----------

  Future<List<DailyOrder>> getOrders(String dailyRecapId) async {
    final db = await LocalDb.instance.database;
    final data = await db.query(
      'daily_order',
      where: 'daily_recap_id = ?',
      whereArgs: [dailyRecapId],
      orderBy: 'urutan',
    );
    return data.map((e) => DailyOrder.fromMap(e)).toList();
  }

  Future<void> upsertOrder(DailyOrder order) async {
    final db = await LocalDb.instance.database;
    final nowStr = DateTime.now().toIso8601String();
    final String effectiveOrderId = order.id ?? const Uuid().v4();

    // JALANKAN ORDER & POSTING LEDGER DALAM SATU TRANSAKSI ATOMIK (ATURAN C)
    await db.transaction((txn) async {
      if (order.id == null) {
        final data = order.toInsertMap()
          ..['id'] = effectiveOrderId
          ..['created_at'] = nowStr
          ..['is_synced'] = 0;
        await txn.insert('daily_order', data);
      } else {
        final data = order.toInsertMap()
          ..['id'] = order.id
          ..['is_synced'] = 0;
        await txn.update(
          'daily_order',
          data,
          where: 'id = ?',
          whereArgs: [order.id!],
        );
      }

      // Posting seluruh efek order ke ledger
      await _syncOrderToLedgerInTxn(txn, effectiveOrderId, order);
    });

    _triggerSync();
  }

  Future<void> deleteOrder(String id) async {
    final db = await LocalDb.instance.database;
    final nowStr = DateTime.now().toIso8601String();

    await db.transaction((txn) async {
      await txn.insert('pending_deletions', {
        'table_name': 'daily_order',
        'record_id': id,
      });

      await txn.delete('daily_order', where: 'id = ?', whereArgs: [id]);

      // SOFT-DELETE TRANSAKSI LEDGER DENGAN SOURCE_TYPE = 'order' & SOURCE_ID = id (ATURAN A)
      final linkedTxs = await txn.query(
        'transactions',
        where: 'source_type = "order" AND source_id = ? AND deleted_at IS NULL',
        whereArgs: [id],
      );

      for (final tx in linkedTxs) {
        final txId = tx['id'] as String;
        await txn.update(
          'transactions',
          {'deleted_at': nowStr, 'updated_at': nowStr, 'is_synced': 0},
          where: 'id = ?',
          whereArgs: [txId],
        );
        await txn.insert('pending_deletions', {
          'table_name': 'transactions',
          'record_id': txId,
        });
      }
    });

    _triggerSync();
  }

  Future<void> _syncOrderToLedgerInTxn(
    Transaction txn,
    String orderId,
    DailyOrder order,
  ) async {
    // 1. Ambil tanggal dari daily_recap
    final recapRows = await txn.query(
      'daily_recap',
      columns: ['tanggal'],
      where: 'id = ?',
      whereArgs: [order.dailyRecapId],
      limit: 1,
    );
    final String dateStr = recapRows.isNotEmpty
        ? (recapRows.first['tanggal'] as String)
        : DateTime.now().toIso8601String().split('T').first;

    // 2. Cari akun dompet yang sesuai di tabel accounts berdasarkan wallet_key eksak
    final targetWalletKey = WalletKeys.mapOrderWalletTypeToKey(order.walletType);
    if (targetWalletKey == null) {
      throw StateError('Tipe dompet "${order.walletType}" tidak dikenali.');
    }

    final accounts = await txn.query(
      'accounts',
      where: 'wallet_key = ? AND is_active = 1 AND deleted_at IS NULL',
      whereArgs: [targetWalletKey],
      limit: 1,
    );

    String? matchedAccountId;
    if (accounts.isNotEmpty) {
      matchedAccountId = accounts.first['id'] as String;
    }

    if (matchedAccountId == null) {
      throw StateError('Dompet untuk "${WalletKeys.defaultName(targetWalletKey)}" belum dibuat di daftar Akun.');
    }

    // Ambil akun tunai fisik
    final cashAccounts = await txn.query(
      'accounts',
      where: 'wallet_key = ? AND is_active = 1 AND deleted_at IS NULL',
      whereArgs: [WalletKeys.cash],
      limit: 1,
    );
    final cashAccountId = cashAccounts.isNotEmpty ? cashAccounts.first['id'] as String : null;

    final nowStr = DateTime.now().toIso8601String();

    // SOFT-DELETE TRANSAKSI LAMA TERLEBIH DAHULU (ATURAN A)
    final existingTxs = await txn.query(
      'transactions',
      where: 'source_type = "order" AND source_id = ? AND deleted_at IS NULL',
      whereArgs: [orderId],
    );
    for (final oldTx in existingTxs) {
      final oldId = oldTx['id'] as String;
      await txn.update(
        'transactions',
        {'deleted_at': nowStr, 'updated_at': nowStr, 'is_synced': 0},
        where: 'id = ?',
        whereArgs: [oldId],
      );
      await txn.insert('pending_deletions', {
        'table_name': 'transactions',
        'record_id': oldId,
      });
    }

    // POSTING EFEK LENGKAP ORDER (ATURAN B):
    // 1. Pemasukan (Income) di dompet order
    if (order.income > 0) {
      await txn.insert('transactions', {
        'id': const Uuid().v4(),
        'tanggal': dateStr,
        'kind': 'income',
        'amount': order.income.round(),
        'account_id': matchedAccountId,
        'pool': 'utama',
        'activity': 'pekerjaan',
        'category': 'Setoran ojol',
        'source_type': 'order',
        'source_id': orderId,
        'status': 'cleared',
        'note': '[order:$orderId] Income #${order.urutan}',
        'created_at': nowStr,
        'updated_at': nowStr,
        'is_synced': 0,
      });
    }

    // 2. Pengeluaran (Expense) di dompet order
    if (order.expense > 0) {
      final isBbm = order.isFuelExpense;
      await txn.insert('transactions', {
        'id': const Uuid().v4(),
        'tanggal': dateStr,
        'kind': 'expense',
        'amount': order.expense.round(),
        'account_id': matchedAccountId,
        'pool': 'utama',
        'activity': isBbm ? 'kendaraan' : 'pekerjaan',
        'category': isBbm ? 'BBM' : 'Operasional ojol',
        'source_type': 'order',
        'source_id': orderId,
        'status': 'cleared',
        'note': '[order:$orderId] Expense #${order.urutan}',
        'created_at': nowStr,
        'updated_at': nowStr,
        'is_synced': 0,
      });
    }

    // 3. Potong Saldo App (Deduct Cash App) -> Pengurangan di dompet aplikasi (Grab/Shopee)
    if (order.deductCashApp > 0) {
      await txn.insert('transactions', {
        'id': const Uuid().v4(),
        'tanggal': dateStr,
        'kind': 'expense',
        'amount': order.deductCashApp.round(),
        'account_id': matchedAccountId,
        'pool': 'utama',
        'activity': 'pekerjaan',
        'category': 'Potongan saldo aplikasi',
        'source_type': 'order',
        'source_id': orderId,
        'status': 'cleared',
        'note': '[order:$orderId] Deduct Saldo App #${order.urutan}',
        'created_at': nowStr,
        'updated_at': nowStr,
        'is_synced': 0,
      });
    }

    // 4. Pembayaran Tunai Pelanggan (Cust Pay) & Kembalian (Cust Change) di Dompet Tunai Fisik
    if (cashAccountId != null) {
      if (order.custPay > 0) {
        await txn.insert('transactions', {
          'id': const Uuid().v4(),
          'tanggal': dateStr,
          'kind': 'income',
          'amount': order.custPay.round(),
          'account_id': cashAccountId,
          'pool': 'utama',
          'activity': 'pekerjaan',
          'category': 'Uang bayar pelanggan',
          'source_type': 'order',
          'source_id': orderId,
          'status': 'cleared',
          'note': '[order:$orderId] Cust Pay #${order.urutan}',
          'created_at': nowStr,
          'updated_at': nowStr,
          'is_synced': 0,
        });
      }

      if (order.custChange > 0) {
        await txn.insert('transactions', {
          'id': const Uuid().v4(),
          'tanggal': dateStr,
          'kind': 'expense',
          'amount': order.custChange.round(),
          'account_id': cashAccountId,
          'pool': 'utama',
          'activity': 'pekerjaan',
          'category': 'Kembalian pelanggan',
          'source_type': 'order',
          'source_id': orderId,
          'status': 'cleared',
          'note': '[order:$orderId] Cust Change #${order.urutan}',
          'created_at': nowStr,
          'updated_at': nowStr,
          'is_synced': 0,
        });
      }
    }

    // 5. Top Up Saldo Dompet -> Transfer dari Sumber (topup_source) ke Dompet Target
    if (order.saldoTopUp > 0) {
      final sourceKey = WalletKeys.mapOrderWalletTypeToKey(order.topupSource);
      if (sourceKey != null) {
        final srcAccounts = await txn.query(
          'accounts',
          where: 'wallet_key = ? AND is_active = 1 AND deleted_at IS NULL',
          whereArgs: [sourceKey],
          limit: 1,
        );
        if (srcAccounts.isNotEmpty) {
          final srcAccId = srcAccounts.first['id'] as String;
          await txn.insert('transactions', {
            'id': const Uuid().v4(),
            'tanggal': dateStr,
            'kind': 'transfer',
            'amount': order.saldoTopUp.round(),
            'account_id': srcAccId,
            'to_account_id': matchedAccountId,
            'pool': 'utama',
            'to_pool': 'utama',
            'activity': 'pekerjaan',
            'category': 'Top Up Dompet',
            'source_type': 'order',
            'source_id': orderId,
            'status': 'cleared',
            'note': '[order:$orderId] Top Up #${order.urutan}',
            'created_at': nowStr,
            'updated_at': nowStr,
            'is_synced': 0,
          });
        }
      }
    }
  }

  // ---------- Petty Cash ----------

  Future<List<PettyCashItem>> getPettyCash(String dailyRecapId) async {
    final db = await LocalDb.instance.database;
    final data = await db.query(
      'petty_cash_item',
      where: 'daily_recap_id = ?',
      whereArgs: [dailyRecapId],
    );
    final rows = data.map((e) => PettyCashItem.fromMap(e)).toList();

    return pettyCashDenoms.map((d) {
      return rows.firstWhere(
        (r) => r.denom == d,
        orElse: () => PettyCashItem(denom: d, qty: 0),
      );
    }).toList();
  }

  Future<void> savePettyCash(
    String dailyRecapId,
    List<PettyCashItem> items,
  ) async {
    final db = await LocalDb.instance.database;

    for (final item in items) {
      // Dapatkan id item petty cash jika sudah ada agar tidak ganti UUID baru terus-menerus
      final existing = await db.query(
        'petty_cash_item',
        where: 'daily_recap_id = ? AND denom = ?',
        whereArgs: [dailyRecapId, item.denom.toString()],
      );
      final id = existing.isNotEmpty
          ? existing.first['id'] as String
          : const Uuid().v4();

      final data = item.toInsertMap(dailyRecapId)
        ..['id'] = id
        ..['is_synced'] = 0;

      await db.insert(
        'petty_cash_item',
        data,
        conflictAlgorithm: ConflictAlgorithm.replace,
      );
    }

    _triggerSync();
  }

  // ---------- Tip & Insentif ----------

  Future<void> saveExtra(
    String dailyRecapId, {
    required double tip,
    required double insentif,
    String? tipWalletType,
    String? insentifWalletType,
  }) async {
    final db = await LocalDb.instance.database;
    final nowStr = DateTime.now().toIso8601String();

    await db.transaction((txn) async {
      await txn.insert('daily_extra', {
        'daily_recap_id': dailyRecapId,
        'tip': tip,
        'insentif': insentif,
        'tip_wallet_type': tipWalletType,
        'insentif_wallet_type': insentifWalletType,
        'is_synced': 0,
      }, conflictAlgorithm: ConflictAlgorithm.replace);

      // Ambil tanggal rekap
      final recapRows = await txn.query(
        'daily_recap',
        columns: ['tanggal'],
        where: 'id = ?',
        whereArgs: [dailyRecapId],
        limit: 1,
      );
      final String dateStr = recapRows.isNotEmpty
          ? (recapRows.first['tanggal'] as String)
          : DateTime.now().toIso8601String().split('T').first;

      // Soft-delete transaksi tip & insentif lama untuk rekap ini
      final oldExtras = await txn.query(
        'transactions',
        where: '(source_type = "tip" OR source_type = "insentif") AND source_id = ? AND deleted_at IS NULL',
        whereArgs: [dailyRecapId],
      );
      for (final oldTx in oldExtras) {
        final oldId = oldTx['id'] as String;
        await txn.update(
          'transactions',
          {'deleted_at': nowStr, 'updated_at': nowStr, 'is_synced': 0},
          where: 'id = ?',
          whereArgs: [oldId],
        );
        await txn.insert('pending_deletions', {
          'table_name': 'transactions',
          'record_id': oldId,
        });
      }

      // Posting Tip ke Ledger jika ada
      if (tip > 0 && tipWalletType != null) {
        final tipKey = WalletKeys.mapOrderWalletTypeToKey(tipWalletType);
        if (tipKey != null) {
          final tipAccounts = await txn.query(
            'accounts',
            where: 'wallet_key = ? AND is_active = 1 AND deleted_at IS NULL',
            whereArgs: [tipKey],
            limit: 1,
          );
          if (tipAccounts.isNotEmpty) {
            await txn.insert('transactions', {
              'id': const Uuid().v4(),
              'tanggal': dateStr,
              'kind': 'income',
              'amount': tip.round(),
              'account_id': tipAccounts.first['id'] as String,
              'pool': 'utama',
              'activity': 'pekerjaan',
              'category': 'Tip ojol',
              'source_type': 'tip',
              'source_id': dailyRecapId,
              'status': 'cleared',
              'note': 'Tip harian ojol',
              'created_at': nowStr,
              'updated_at': nowStr,
              'is_synced': 0,
            });
          }
        }
      }

      // Posting Insentif ke Ledger jika ada
      if (insentif > 0 && insentifWalletType != null) {
        final insKey = WalletKeys.mapOrderWalletTypeToKey(insentifWalletType);
        if (insKey != null) {
          final insAccounts = await txn.query(
            'accounts',
            where: 'wallet_key = ? AND is_active = 1 AND deleted_at IS NULL',
            whereArgs: [insKey],
            limit: 1,
          );
          if (insAccounts.isNotEmpty) {
            await txn.insert('transactions', {
              'id': const Uuid().v4(),
              'tanggal': dateStr,
              'kind': 'income',
              'amount': insentif.round(),
              'account_id': insAccounts.first['id'] as String,
              'pool': 'utama',
              'activity': 'pekerjaan',
              'category': 'Insentif ojol',
              'source_type': 'insentif',
              'source_id': dailyRecapId,
              'status': 'cleared',
              'note': 'Insentif harian ojol',
              'created_at': nowStr,
              'updated_at': nowStr,
              'is_synced': 0,
            });
          }
        }
      }
    });

    _triggerSync();
  }

  // ---------- Dashboard Data ----------

  Future<Map<String, double>> getPlatformIncomeDistribution() async {
    final db = await LocalDb.instance.database;
    final data = await db.rawQuery('''
      SELECT platform, SUM(income) as total_income
      FROM daily_order
      WHERE platform IS NOT NULL AND platform != '' AND income > 0
      GROUP BY platform
      ORDER BY total_income DESC
    ''');

    final result = <String, double>{};
    for (final row in data) {
      final platform = row['platform'] as String;
      final income = (row['total_income'] as num?)?.toDouble() ?? 0.0;
      result[platform] = income;
    }
    return result;
  }

  // ---------- Helper ----------

  void _triggerSync() {
    // Jalankan sinkronisasi secara asynchronous di background
    Future.microtask(() => SyncService.sync());
  }

  // ---------- Periodic Queries for Reports & Exports ----------

  Future<List<DailyRecap>> getRecapsInPeriod(
    DateTime start,
    DateTime end,
  ) async {
    final startStr = start.toIso8601String().split('T').first;
    final endStr = end.toIso8601String().split('T').first;
    final db = await LocalDb.instance.database;
    final data = await db.query(
      'daily_recap_summary',
      where: 'tanggal BETWEEN ? AND ?',
      whereArgs: [startStr, endStr],
      orderBy: 'tanggal DESC',
    );
    return data.map((e) => DailyRecap.fromSummaryMap(e)).toList();
  }

  Future<Map<String, double>> getPlatformIncomeDistributionInPeriod(
    DateTime start,
    DateTime end,
  ) async {
    final startStr = start.toIso8601String().split('T').first;
    final endStr = end.toIso8601String().split('T').first;
    final db = await LocalDb.instance.database;
    final data = await db.rawQuery(
      '''
      SELECT o.platform, SUM(o.income) as total_income
      FROM daily_order o
      INNER JOIN daily_recap r ON o.daily_recap_id = r.id
      WHERE r.tanggal BETWEEN ? AND ? 
        AND o.platform IS NOT NULL 
        AND o.platform != '' 
        AND o.income > 0
      GROUP BY o.platform
      ORDER BY total_income DESC
    ''',
      [startStr, endStr],
    );

    final result = <String, double>{};
    for (final row in data) {
      final platform = row['platform'] as String;
      final income = (row['total_income'] as num?)?.toDouble() ?? 0.0;
      result[platform] = income;
    }
    return result;
  }

  Future<List<Map<String, dynamic>>> getRawOrdersInPeriod(
    DateTime start,
    DateTime end,
  ) async {
    final startStr = start.toIso8601String().split('T').first;
    final endStr = end.toIso8601String().split('T').first;
    final db = await LocalDb.instance.database;
    return await db.rawQuery(
      '''
      SELECT o.*, r.tanggal as recap_tanggal
      FROM daily_order o
      INNER JOIN daily_recap r ON o.daily_recap_id = r.id
      WHERE r.tanggal BETWEEN ? AND ?
      ORDER BY r.tanggal DESC, o.urutan ASC
    ''',
      [startStr, endStr],
    );
  }

  Future<List<SaldoMutation>> getWalletMutations(
    String walletIdentifier,
    DateTime start,
    DateTime end,
  ) async {
    final startStr = start.toIso8601String().split('T').first;
    final endStr = end.toIso8601String().split('T').first;
    final db = await LocalDb.instance.database;

    // 1. Normalisasi identifier ke wallet_key jika ada
    String targetWalletKey =
        WalletKeys.mapOrderWalletTypeToKey(walletIdentifier) ?? walletIdentifier;
    if (walletIdentifier == 'bca') targetWalletKey = WalletKeys.bcaUtama;
    if (walletIdentifier == 'cash') targetWalletKey = WalletKeys.cash;

    // 2. Temukan akun di database berdasarkan ID atau wallet_key
    List<Map<String, dynamic>> accountRows = await db.query(
      'accounts',
      where: 'deleted_at IS NULL AND (id = ? OR wallet_key = ?)',
      whereArgs: [walletIdentifier, targetWalletKey],
      limit: 1,
    );

    // Fallback pencarian bila wallet_key belum terpasang (misal akun Tunai)
    if (accountRows.isEmpty && targetWalletKey == WalletKeys.cash) {
      accountRows = await db.query(
        'accounts',
        where:
            'deleted_at IS NULL AND (LOWER(name) = "tunai" OR LOWER(name) LIKE "%tunai%")',
        limit: 1,
      );
    }

    if (accountRows.isEmpty) {
      return [];
    }

    final account = accountRows.first;
    final accountId = account['id'] as String;
    final double openingBalance =
        (account['opening_balance'] as num?)?.toDouble() ?? 0.0;
    final String? openingDateStr = account['opening_date'] as String?;

    // 3. Hitung saldo awal periode (opening_balance + selisih transaksi sebelum startStr, menghormati opening_date)
    double startPeriodBalance = openingBalance;

    final prevTxQuery = '''
      SELECT 
        SUM(CASE 
          WHEN kind = 'income' AND account_id = ? THEN amount
          WHEN kind = 'expense' AND account_id = ? THEN -amount
          WHEN kind = 'transfer' AND to_account_id = ? THEN amount
          WHEN kind = 'transfer' AND account_id = ? THEN -amount
          ELSE 0 
        END) as net_diff
      FROM transactions
      WHERE (account_id = ? OR to_account_id = ?)
        AND status = 'cleared'
        AND deleted_at IS NULL
        AND tanggal < ?
        AND (? IS NULL OR tanggal >= ?)
    ''';

    final prevRows = await db.rawQuery(prevTxQuery, [
      accountId,
      accountId,
      accountId,
      accountId,
      accountId,
      accountId,
      startStr,
      openingDateStr,
      openingDateStr,
    ]);

    if (prevRows.isNotEmpty && prevRows.first['net_diff'] != null) {
      startPeriodBalance += (prevRows.first['net_diff'] as num).toDouble();
    }

    // 4. Ambil semua transaksi cleared dalam periode [startStr, endStr]
    final txQuery = '''
      SELECT t.*,
             from_acc.name as from_acc_name,
             to_acc.name as to_acc_name
      FROM transactions t
      LEFT JOIN accounts from_acc ON t.account_id = from_acc.id
      LEFT JOIN accounts to_acc ON t.to_account_id = to_acc.id
      WHERE (t.account_id = ? OR t.to_account_id = ?)
        AND t.status = 'cleared'
        AND t.deleted_at IS NULL
        AND t.tanggal BETWEEN ? AND ?
        AND (? IS NULL OR t.tanggal >= ?)
      ORDER BY t.tanggal ASC, t.created_at ASC
    ''';

    final txRows = await db.rawQuery(txQuery, [
      accountId,
      accountId,
      startStr,
      endStr,
      openingDateStr,
      openingDateStr,
    ]);

    final List<SaldoMutation> mutations = [];
    double currentBalance = startPeriodBalance;

    // Baris pertama: Saldo Awal Periode
    mutations.add(
      SaldoMutation(
        tanggal: start,
        keterangan: 'Saldo Awal',
        debit: 0,
        kredit: 0,
        runningBalance: currentBalance,
      ),
    );

    for (final tx in txRows) {
      final kind = tx['kind'] as String;
      final amount = (tx['amount'] as num).toDouble();
      final tanggalStr = tx['tanggal'] as String;
      final txDate = DateTime.tryParse(tanggalStr) ?? start;
      final note = (tx['note'] as String?)?.trim() ?? '';
      final category = (tx['category'] as String?)?.trim() ?? '';
      final fromAccId = tx['account_id'] as String;
      final toAccId = tx['to_account_id'] as String?;
      final fromName = tx['from_acc_name'] as String? ?? 'Rekening';
      final toName = tx['to_acc_name'] as String? ?? 'Rekening Lain';

      double debit = 0;
      double kredit = 0;
      String keterangan = '';

      if (kind == 'income') {
        kredit = amount;
        keterangan = note.isNotEmpty
            ? note
            : (category.isNotEmpty ? category : 'Pemasukan');
      } else if (kind == 'expense') {
        debit = amount;
        keterangan = note.isNotEmpty
            ? note
            : (category.isNotEmpty ? category : 'Pengeluaran');
      } else if (kind == 'transfer') {
        if (fromAccId == accountId) {
          debit = amount;
          keterangan =
              'Transfer ke $toName${note.isNotEmpty ? ' ($note)' : ''}';
        } else if (toAccId == accountId) {
          kredit = amount;
          keterangan =
              'Transfer dari $fromName${note.isNotEmpty ? ' ($note)' : ''}';
        }
      }

      currentBalance += (kredit - debit);

      mutations.add(
        SaldoMutation(
          tanggal: txDate,
          keterangan: keterangan,
          debit: debit,
          kredit: kredit,
          runningBalance: currentBalance,
        ),
      );
    }

    return mutations;
  }

  // ---------- Fuel Fillings (Pengisian BBM) ----------

  Future<List<FuelFilling>> getFuelFillings(String dailyRecapId) async {
    final db = await LocalDb.instance.database;
    final data = await db.query(
      'fuel_fillings',
      where: 'daily_recap_id = ?',
      whereArgs: [dailyRecapId],
      orderBy: 'tanggal DESC, created_at DESC',
    );
    return data.map((e) => FuelFilling.fromMap(e)).toList();
  }

  Future<List<FuelFilling>> getAllFuelFillings({int limit = 100}) async {
    final db = await LocalDb.instance.database;
    final data = await db.query(
      'fuel_fillings',
      orderBy: 'tanggal DESC, created_at DESC',
      limit: limit,
    );
    return data.map((e) => FuelFilling.fromMap(e)).toList();
  }

  Future<void> addFuelFilling(FuelFilling filling) async {
    final db = await LocalDb.instance.database;
    await db.insert('fuel_fillings', filling.toInsertMap());
    _triggerSync();
  }

  Future<void> updateFuelFilling(FuelFilling filling) async {
    final db = await LocalDb.instance.database;
    await db.update(
      'fuel_fillings',
      filling.toInsertMap(),
      where: 'id = ?',
      whereArgs: [filling.id],
    );
    _triggerSync();
  }

  Future<void> deleteFuelFilling(String id) async {
    final db = await LocalDb.instance.database;
    await db.transaction((txn) async {
      await txn.insert('pending_deletions', {
        'table_name': 'fuel_fillings',
        'record_id': id,
      });
      await txn.delete('fuel_fillings', where: 'id = ?', whereArgs: [id]);

      final now = DateTime.now().toIso8601String();
      await txn.update(
        'transactions',
        {'deleted_at': now, 'updated_at': now, 'is_synced': 0},
        where: 'fuel_filling_id = ? AND deleted_at IS NULL',
        whereArgs: [id],
      );
    });
    _triggerSync();
  }

  /// Menghitung total liter BBM yang masuk untuk rekap tertentu (dari tabel fuel_fillings)
  Future<double> getTotalFuelLiterForRecap(String dailyRecapId) async {
    final db = await LocalDb.instance.database;
    final result = await db.rawQuery(
      'SELECT SUM(liter) as total FROM fuel_fillings WHERE daily_recap_id = ?',
      [dailyRecapId],
    );
    return (result.first['total'] as num?)?.toDouble() ?? 0.0;
  }

  /// Menghitung estimasi sisa BBM berdasarkan liter masuk - liter terpakai (dari KML)
  /// Ini untuk keperluan alert 0.5L di dashboard
  Future<double> getEstimatedFuelRemaining(String dailyRecapId) async {
    final recap = await getRecapById(dailyRecapId);
    if (recap == null) return 0.0;

    final totalLiterMasuk = await getTotalFuelLiterForRecap(dailyRecapId);
    final literTerpakai =
        recap.literTerpakai; // Sudah dihitung di view (jarak / KML)

    return totalLiterMasuk - literTerpakai;
  }

  /// Mendapatkan rekap by ID (helper)
  Future<DailyRecap?> getRecapById(String id) async {
    final db = await LocalDb.instance.database;
    final data = await db.query(
      'daily_recap_summary',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    if (data.isEmpty) return null;
    return DailyRecap.fromSummaryMap(data.first);
  }
}
