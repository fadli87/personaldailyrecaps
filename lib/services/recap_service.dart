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

    if (order.id == null) {
      final data = order.toInsertMap()
        ..['id'] = effectiveOrderId
        ..['created_at'] = nowStr
        ..['is_synced'] = 0;
      await db.insert('daily_order', data);
    } else {
      final data = order.toInsertMap()
        ..['id'] = order.id
        ..['is_synced'] = 0;
      await db.update(
        'daily_order',
        data,
        where: 'id = ?',
        whereArgs: [order.id!],
      );
    }

    // POSTING KE TRANSACTIONS LEDGER:
    // Menghubungkan pemasukan / pengeluaran order ojol ke buku kas keuangan
    try {
      await _syncOrderToLedger(db, effectiveOrderId, order);
    } catch (e) {
      // Jangan gagalkan penyimpanan order jika posting ledger bermasalah
    }

    _triggerSync();
  }

  Future<void> deleteOrder(String id) async {
    final db = await LocalDb.instance.database;

    await db.insert('pending_deletions', {
      'table_name': 'daily_order',
      'record_id': id,
    });

    await db.delete('daily_order', where: 'id = ?', whereArgs: [id]);

    // Hapus juga transaksi ledger yang tertaut dengan order ini
    try {
      await db.delete(
        'transactions',
        where: 'note LIKE ?',
        whereArgs: ['%[order:$id]%'],
      );
    } catch (_) {}

    _triggerSync();
  }

  Future<void> _syncOrderToLedger(
    Database db,
    String orderId,
    DailyOrder order,
  ) async {
    // 1. Ambil tanggal dari daily_recap
    final recapRows = await db.query(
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

    final accounts = await db.query(
      'accounts',
      where: 'wallet_key = ? AND is_active = 1 AND deleted_at IS NULL',
      whereArgs: [targetWalletKey],
      limit: 1,
    );

    String? matchedAccountId;
    if (accounts.isNotEmpty) {
      matchedAccountId = accounts.first['id'] as String;
    } else {
      // Fallback transisi jika wallet_key belum diset di db:
      final allAccounts = await db.query(
        'accounts',
        where: 'is_active = 1 AND deleted_at IS NULL',
      );
      for (final acc in allAccounts) {
        final accName = (acc['name'] as String).toLowerCase();
        final accId = acc['id'] as String;
        if (targetWalletKey == WalletKeys.shopeefood && (accName.contains('shopee') || accName.contains('spay'))) {
          matchedAccountId = accId;
          break;
        } else if (targetWalletKey == WalletKeys.grabOvo && accName.contains('ovo')) {
          matchedAccountId = accId;
          break;
        } else if (targetWalletKey == WalletKeys.bcaUtama && accName.contains('bca') && !accName.contains('cadangan')) {
          matchedAccountId = accId;
          break;
        } else if (targetWalletKey == WalletKeys.grabKredit && accName.contains('grab kredit')) {
          matchedAccountId = accId;
          break;
        } else if (targetWalletKey == WalletKeys.grabTunai && accName.contains('grab tunai')) {
          matchedAccountId = accId;
          break;
        } else if (targetWalletKey == WalletKeys.cash && (accName == 'tunai' || accName == 'cash' || accName.contains('kas tunai'))) {
          matchedAccountId = accId;
          break;
        }
      }
    }

    // TIDAK BOLEH fallback ke accounts.first!
    if (matchedAccountId == null) {
      throw StateError('Dompet untuk "${WalletKeys.defaultName(targetWalletKey)}" belum dibuat di daftar Akun. Silakan buat dompet tersebut terlebih dahulu.');
    }

    // Hapus transaksi lama yang terkait dengan order ini jika sebelumnya sudah ada
    await db.delete(
      'transactions',
      where: 'note LIKE ?',
      whereArgs: ['%[order:$orderId]%'],
    );

    final nowStr = DateTime.now().toIso8601String();
    final noteTag =
        '[order:$orderId] ${order.keterangan ?? "Order Ojol #${order.urutan}"}';

    // Jika ada pemasukan (income)
    if (order.income > 0) {
      final txId = const Uuid().v4();
      await db.insert('transactions', {
        'id': txId,
        'tanggal': dateStr,
        'kind': 'income',
        'amount': order.income.round(),
        'account_id': matchedAccountId,
        'pool': 'utama',
        'activity': 'ojol',
        'category': 'Setoran ojol',
        'status': 'cleared',
        'note': noteTag,
        'created_at': nowStr,
        'updated_at': nowStr,
        'is_synced': 0,
      });
    }

    // Jika ada pengeluaran (expense)
    if (order.expense > 0) {
      final txId = const Uuid().v4();
      final isBbm = order.isFuelExpense;
      await db.insert('transactions', {
        'id': txId,
        'tanggal': dateStr,
        'kind': 'expense',
        'amount': order.expense.round(),
        'account_id': matchedAccountId,
        'pool': 'utama',
        'activity': isBbm ? 'kendaraan' : 'ojol',
        'category': isBbm ? 'BBM' : 'Operasional ojol',
        'status': 'cleared',
        'note': noteTag,
        'created_at': nowStr,
        'updated_at': nowStr,
        'is_synced': 0,
      });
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

    await db.insert('daily_extra', {
      'daily_recap_id': dailyRecapId,
      'tip': tip,
      'insentif': insentif,
      'tip_wallet_type': tipWalletType,
      'insentif_wallet_type': insentifWalletType,
      'is_synced': 0,
    }, conflictAlgorithm: ConflictAlgorithm.replace);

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
    String walletType,
    DateTime start,
    DateTime end,
  ) async {
    final startStr = start.toIso8601String().split('T').first;
    final endStr = end.toIso8601String().split('T').first;
    final db = await LocalDb.instance.database;

    final recapsData = await db.query(
      'daily_recap_summary',
      where: 'tanggal BETWEEN ? AND ?',
      whereArgs: [startStr, endStr],
      orderBy: 'tanggal ASC',
    );
    final recaps = recapsData.map((e) => DailyRecap.fromSummaryMap(e)).toList();

    final ordersData = await db.rawQuery(
      '''
      SELECT o.*, r.tanggal as recap_tanggal
      FROM daily_order o
      INNER JOIN daily_recap r ON o.daily_recap_id = r.id
      WHERE r.tanggal BETWEEN ? AND ?
      ORDER BY r.tanggal ASC, o.urutan ASC
    ''',
      [startStr, endStr],
    );
    final orders = ordersData.map((e) => DailyOrder.fromMap(e)).toList();

    final List<SaldoMutation> mutations = [];
    if (recaps.isEmpty) return mutations;

    final firstRecap = recaps.first;
    double currentBalance = 0;

    if (walletType == 'cash') {
      currentBalance = firstRecap.cashAwal;
    } else if (walletType == 'shopeefood') {
      currentBalance = firstRecap.saldoAwalApp;
    } else if (walletType == 'grab_kredit') {
      currentBalance = firstRecap.saldoAwalGrabKredit;
    } else if (walletType == 'grab_tunai') {
      currentBalance = firstRecap.saldoAwalGrabTunai;
    } else if (walletType == 'grab_ovo') {
      currentBalance = firstRecap.saldoAwalGrabOvo;
    } else if (walletType == 'mandiri') {
      currentBalance = firstRecap.saldoAwalMandiri;
    } else if (walletType == 'bca') {
      currentBalance = firstRecap.saldoAwalBca;
    }

    for (final recap in recaps) {
      if (recap.id != firstRecap.id) {
        double dayStartBalance = 0;
        if (walletType == 'cash') {
          dayStartBalance = recap.cashAwal;
        } else if (walletType == 'shopeefood') {
          dayStartBalance = recap.saldoAwalApp;
        } else if (walletType == 'grab_kredit') {
          dayStartBalance = recap.saldoAwalGrabKredit;
        } else if (walletType == 'grab_tunai') {
          dayStartBalance = recap.saldoAwalGrabTunai;
        } else if (walletType == 'grab_ovo') {
          dayStartBalance = recap.saldoAwalGrabOvo;
        } else if (walletType == 'mandiri') {
          dayStartBalance = recap.saldoAwalMandiri;
        } else if (walletType == 'bca') {
          dayStartBalance = recap.saldoAwalBca;
        }

        if (currentBalance != dayStartBalance) {
          mutations.add(
            SaldoMutation(
              tanggal: recap.tanggal,
              keterangan: 'Penyesuaian Saldo Awal Hari',
              debit: currentBalance > dayStartBalance
                  ? (currentBalance - dayStartBalance)
                  : 0,
              kredit: dayStartBalance > currentBalance
                  ? (dayStartBalance - currentBalance)
                  : 0,
              runningBalance: dayStartBalance,
            ),
          );
          currentBalance = dayStartBalance;
        }
      } else {
        mutations.add(
          SaldoMutation(
            tanggal: recap.tanggal,
            keterangan: 'Saldo Awal',
            debit: 0,
            kredit: 0,
            runningBalance: currentBalance,
          ),
        );
      }

      final dayOrders = orders
          .where((o) => o.dailyRecapId == recap.id)
          .toList();

      for (final o in dayOrders) {
        double credit = 0;
        double debit = 0;

        if (walletType == 'cash') {
          credit = o.custPay + (o.walletType == 'cash' ? o.income : 0);
          debit =
              o.custChange +
              (o.topupSource == 'cash' ? o.saldoTopUp : 0) +
              (o.walletType == 'cash' ? o.expense : 0);
        } else {
          if (o.walletType == walletType) {
            credit = o.income + o.saldoTopUp;
            debit = o.expense + o.deductCashApp;
          }
          if (o.topupSource == walletType) {
            debit += o.saldoTopUp;
          }
        }

        if (credit > 0 || debit > 0) {
          currentBalance += credit - debit;

          String ket = '';
          if (o.platform != null && o.platform!.isNotEmpty) {
            ket = '${o.platform} (Order ${o.urutan})';
          } else if (o.keterangan != null && o.keterangan!.isNotEmpty) {
            ket = o.keterangan!;
          } else if (o.income > 0) {
            ket = 'Pemasukan (Order ${o.urutan})';
          } else if (o.expense > 0) {
            ket = 'Pengeluaran (Order ${o.urutan})';
          } else if (o.saldoTopUp > 0) {
            ket = 'Top Up';
          } else {
            ket = 'Transaksi ${o.urutan}';
          }

          mutations.add(
            SaldoMutation(
              tanggal: recap.tanggal,
              keterangan: ket,
              debit: debit,
              kredit: credit,
              runningBalance: currentBalance,
            ),
          );
        }
      }

      // Add tip mutation if it matches the current wallet type
      if (recap.tip > 0 && recap.tipWalletType == walletType) {
        currentBalance += recap.tip;
        mutations.add(
          SaldoMutation(
            tanggal: recap.tanggal,
            keterangan: 'Tip Harian',
            debit: 0,
            kredit: recap.tip,
            runningBalance: currentBalance,
          ),
        );
      }

      // Add insentif mutation if it matches the current wallet type
      if (recap.insentif > 0 && recap.insentifWalletType == walletType) {
        currentBalance += recap.insentif;
        mutations.add(
          SaldoMutation(
            tanggal: recap.tanggal,
            keterangan: 'Insentif / Bonus Harian',
            debit: 0,
            kredit: recap.insentif,
            runningBalance: currentBalance,
          ),
        );
      }
    }

    // --- INTEGRASI SATU SUMBER KEBENARAN DARI BUKU KAS (TRANSACTIONS) ---
    // Cari id akun yang sesuai dengan walletType
    final targetWalletKey = WalletKeys.mapOrderWalletTypeToKey(walletType);
    final accountRows = await db.query(
      'accounts',
      where: 'deleted_at IS NULL AND (wallet_key = ? OR id = ?)',
      whereArgs: [targetWalletKey ?? walletType, walletType],
    );

    if (accountRows.isNotEmpty) {
      final accId = accountRows.first['id'] as String;
      // Ambil transaksi ledger langsung di akun ini dalam rentang tanggal
      final ledgerTxs = await db.query(
        'transactions',
        where: 'deleted_at IS NULL AND status = "cleared" AND (account_id = ? OR to_account_id = ?) AND tanggal BETWEEN ? AND ?',
        whereArgs: [accId, accId, startStr, endStr],
        orderBy: 'tanggal ASC, created_at ASC',
      );

      for (final tx in ledgerTxs) {
        final txNote = tx['note'] as String? ?? '';
        // Abaikan transaksi yang merupakan cermin dari [order:...] agar tidak dihitung ganda
        if (txNote.contains('[order:')) continue;

        final txKind = tx['kind'] as String;
        final txAmount = ((tx['amount'] as num?)?.toDouble()) ?? 0.0;
        final txTanggal = DateTime.parse(tx['tanggal'] as String);
        final txCategory = tx['category'] as String?;
        final txAccId = tx['account_id'] as String;
        final txToAccId = tx['to_account_id'] as String?;

        double debit = 0;
        double credit = 0;

        if (txKind == 'income') {
          credit = txAmount;
        } else if (txKind == 'expense') {
          debit = txAmount;
        } else if (txKind == 'transfer') {
          if (txAccId == accId) {
            debit = txAmount;
          } else if (txToAccId == accId) {
            credit = txAmount;
          }
        }

        currentBalance += (credit - debit);

        String ket = txNote.isNotEmpty
            ? txNote
            : (txCategory ?? (txKind == 'income' ? 'Pemasukan Kas' : 'Pengeluaran Kas'));

        mutations.add(
          SaldoMutation(
            tanggal: txTanggal,
            keterangan: ket,
            debit: debit,
            kredit: credit,
            runningBalance: currentBalance,
          ),
        );
      }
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
