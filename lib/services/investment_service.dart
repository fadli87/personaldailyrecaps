import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';
import '../logic/ledger_math.dart';
import '../models/account.dart';
import '../models/asset_valuation.dart';
import 'debt_service.dart';
import 'ledger_service.dart';
import 'local_db.dart';
import 'sync_service.dart';

class InvestmentAssetSummary {
  final Account account;
  final int modal;
  final int marketValue;
  final DateTime? lastValuationDate;
  final bool isInProcess;

  const InvestmentAssetSummary({
    required this.account,
    required this.modal,
    required this.marketValue,
    this.lastValuationDate,
    this.isInProcess = false,
  });

  int get profitLoss => marketValue - modal;
  double get profitLossPercent =>
      modal > 0 ? (profitLoss / modal) * 100.0 : 0.0;
  double? get avgBuyPrice =>
      (account.quantity != null && account.quantity! > 0 && modal > 0)
          ? (modal / account.quantity!)
          : null;
}

class InvestmentPortfolioSummary {
  final List<InvestmentAssetSummary> items;
  final int totalModal;
  final int totalMarketValue;

  const InvestmentPortfolioSummary({
    required this.items,
    required this.totalModal,
    required this.totalMarketValue,
  });

  int get totalProfitLoss => totalMarketValue - totalModal;
  double get totalProfitLossPercent =>
      totalModal > 0 ? (totalProfitLoss / totalModal) * 100.0 : 0.0;
}

class NetWorthSummary {
  final int totalLiquidity;
  final int totalAssetMarketValue;
  final int totalDebtRemaining;

  const NetWorthSummary({
    required this.totalLiquidity,
    required this.totalAssetMarketValue,
    required this.totalDebtRemaining,
  });

  int get netWorth => totalLiquidity + totalAssetMarketValue;
  int get afterDebt => netWorth - totalDebtRemaining;
}

enum InvestmentHistoryKind { buy, sell, valuation, income, expense, correction }

class InvestmentHistoryItem {
  final String id;
  final InvestmentHistoryKind kind;
  final DateTime date;
  final DateTime createdAt;
  final String title;
  final String subtitle;
  final int? amount;
  final bool canSoftDelete;

  const InvestmentHistoryItem({
    required this.id,
    required this.kind,
    required this.date,
    required this.createdAt,
    required this.title,
    required this.subtitle,
    this.amount,
    this.canSoftDelete = true,
  });
}

class InvestmentService {
  final LedgerService _ledgerService;
  final DebtService _debtService;

  InvestmentService({
    LedgerService? ledgerService,
    DebtService? debtService,
  })  : _ledgerService = ledgerService ?? LedgerService(),
        _debtService = debtService ?? DebtService();

  /// Poin X.1: Menentukan apakah aset berbasis unit (emas, saham, crypto, dll).
  static bool isUnitBasedAsset(Account account) {
    return (account.unit != null && account.unit!.trim().isNotEmpty) ||
        (account.quantity != null && account.quantity! > 0);
  }

  /// Poin X.4: Konsistensi jenis aset dan satuan (jika unit = gram, jenis hanya boleh Emas/Logam).
  static bool isSubtypeUnitConsistent({String? subtype, String? unit}) {
    if (unit == null || unit.trim().isEmpty) return true;
    final u = unit.trim().toLowerCase();
    if (u == 'gram' || u == 'gr' || u == 'g') {
      final s = (subtype ?? '').trim().toLowerCase();
      return s.contains('emas') || s.contains('logam');
    }
    return true;
  }

  /// Poin X.2: Mendeteksi nilai pasar tidak wajar (> 10x modal atau < 0.1x modal).
  static ({bool needsConfirmation, double ratio}) checkValuationAnomaly({
    required int modal,
    required int newMarketValue,
  }) {
    if (modal <= 0) {
      return (needsConfirmation: false, ratio: 1.0);
    }
    final ratio = newMarketValue / modal;
    final isAnomaly = newMarketValue > modal * 10 || ratio < 0.1;
    return (needsConfirmation: isAnomaly, ratio: ratio);
  }

  Future<List<Account>> getInvestmentAccounts({bool activeOnly = true}) async {
    final all = await _ledgerService.getAccounts(activeOnly: activeOnly);
    return all.where((a) => a.isAssetOrInvestment).toList();
  }

  Future<List<AssetValuation>> getValuations(String accountId) async {
    final db = await LocalDb.instance.database;
    final rows = await db.query(
      'asset_valuations',
      where: 'account_id = ? AND deleted_at IS NULL',
      whereArgs: [accountId],
      orderBy: 'date DESC, created_at DESC',
    );
    return rows.map(AssetValuation.fromMap).toList();
  }

  Future<AssetValuation?> getLatestValuation(String accountId) async {
    final db = await LocalDb.instance.database;
    final rows = await db.query(
      'asset_valuations',
      where: 'account_id = ? AND deleted_at IS NULL',
      whereArgs: [accountId],
      orderBy: 'date DESC, created_at DESC',
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return AssetValuation.fromMap(rows.first);
  }

  Future<InvestmentPortfolioSummary> getPortfolioSummary() async {
    final accounts = await getInvestmentAccounts(activeOnly: true);
    final balances = await _ledgerService.getAccountBalances();
    final balMap = <String, int>{
      for (final b in balances) b.accountId: b.balance,
    };

    final items = <InvestmentAssetSummary>[];
    int totalModal = 0;
    int totalMarket = 0;

    for (final acc in accounts) {
      final modal = balMap[acc.id] ?? acc.openingBalance;
      final latestVal = await getLatestValuation(acc.id);
      final marketValue = latestVal?.value ?? modal;
      totalModal += modal;
      totalMarket += marketValue;
      final isInProcess =
          latestVal?.note?.toLowerCase().contains('dalam proses') ?? false;
      items.add(InvestmentAssetSummary(
        account: acc,
        modal: modal,
        marketValue: marketValue,
        lastValuationDate: latestVal?.date,
        isInProcess: isInProcess,
      ));
    }

    return InvestmentPortfolioSummary(
      items: items,
      totalModal: totalModal,
      totalMarketValue: totalMarket,
    );
  }

  Future<NetWorthSummary> getNetWorthSummary() async {
    final balances = await _ledgerService.getAccountBalances();
    int totalLiquidity = 0;
    for (final b in balances) {
      if (b.kind != 'aset' && b.kind != 'investasi') {
        totalLiquidity += b.balance;
      }
    }

    final portfolio = await getPortfolioSummary();
    final debtSummary = await _debtService.getDebtSummary();

    return NetWorthSummary(
      totalLiquidity: totalLiquidity,
      totalAssetMarketValue: portfolio.totalMarketValue,
      totalDebtRemaining: debtSummary.totalRemaining,
    );
  }

  /// Upsert valuasi pasar berdasarkan (account_id, date) agar tidak 409 saat diupdate di tanggal yang sama.
  Future<void> upsertValuation({
    required String accountId,
    required DateTime date,
    required int value,
    double? quantity,
    int? unitPrice,
    String? note,
  }) async {
    final db = await LocalDb.instance.database;
    final dateStr = DateTime(date.year, date.month, date.day)
        .toIso8601String()
        .split('T')
        .first;
    final nowStr = DateTime.now().toIso8601String();

    await db.transaction((txn) async {
      final existing = await txn.query(
        'asset_valuations',
        columns: ['id'],
        where: 'account_id = ? AND date = ?',
        whereArgs: [accountId, dateStr],
        limit: 1,
      );

      if (existing.isEmpty) {
        await txn.insert('asset_valuations', {
          'id': const Uuid().v4(),
          'account_id': accountId,
          'date': dateStr,
          'value': value,
          'quantity': quantity,
          'unit_price': unitPrice,
          'note': note,
          'created_at': nowStr,
          'updated_at': nowStr,
          'deleted_at': null,
          'is_synced': 0,
        });
      } else {
        await txn.update(
          'asset_valuations',
          {
            'value': value,
            'quantity': quantity,
            'unit_price': unitPrice,
            'note': note,
            'updated_at': nowStr,
            'deleted_at': null,
            'is_synced': 0,
          },
          where: 'id = ?',
          whereArgs: [existing.first['id']],
        );
      }

      if (quantity != null) {
        await txn.update(
          'accounts',
          {
            'quantity': quantity,
            'updated_at': nowStr,
            'is_synced': 0,
          },
          where: 'id = ?',
          whereArgs: [accountId],
        );
      }
    });

    Future.microtask(() => SyncService.sync());
  }

  /// Beli / top-up produk investasi: dicatat sebagai Transfer dari dompet ke akun investasi.
  Future<void> buyInvestment({
    required String fromWalletId,
    required String assetId,
    required int amount,
    required DateTime tanggal,
    double? addQuantity,
    String? note,
  }) async {
    if (amount <= 0) {
      throw ArgumentError('Nominal beli harus lebih dari 0.');
    }
    final db = await LocalDb.instance.database;
    final nowStr = DateTime.now().toIso8601String();
    final dateStr = DateTime(tanggal.year, tanggal.month, tanggal.day)
        .toIso8601String()
        .split('T')
        .first;

    if (addQuantity != null && addQuantity > 0) {
      final assetRows = await db.query(
        'accounts',
        columns: ['quantity', 'unit'],
        where: 'id = ?',
        whereArgs: [assetId],
        limit: 1,
      );
      if (assetRows.isNotEmpty) {
        final unit = assetRows.first['unit'] as String?;
        if (unit == null || unit.trim().isEmpty) {
          throw ArgumentError('Quantity wajib disertai satuan (unit).');
        }
      }
    }

    await db.transaction((txn) async {
      await txn.insert('transactions', {
        'id': const Uuid().v4(),
        'tanggal': dateStr,
        'kind': 'transfer',
        'amount': amount,
        'account_id': fromWalletId,
        'to_account_id': assetId,
        'pool': 'utama',
        'to_pool': 'utama',
        'activity': 'pribadi',
        'category': 'Transfer',
        'status': 'cleared',
        'note': note ?? 'Top up investasi',
        'created_at': nowStr,
        'updated_at': nowStr,
        'deleted_at': null,
        'is_synced': 0,
      });

      if (addQuantity != null && addQuantity > 0) {
        final assetRows = await txn.query(
          'accounts',
          columns: ['quantity'],
          where: 'id = ?',
          whereArgs: [assetId],
          limit: 1,
        );
        final oldQty = assetRows.isNotEmpty
            ? ((assetRows.first['quantity'] as num?)?.toDouble() ?? 0.0)
            : 0.0;
        await txn.update(
          'accounts',
          {
            'quantity': oldQty + addQuantity,
            'updated_at': nowStr,
            'is_synced': 0,
          },
          where: 'id = ?',
          whereArgs: [assetId],
        );
      }
    });

    Future.microtask(() => SyncService.sync());
  }

  /// Menghitung rincian penjualan proporsional sebelum disimpan (untuk dialog konfirmasi).
  ({int modalReduced, int gainOrLoss}) previewSell({
    required int modalBefore,
    required int marketValueBefore,
    required int sellAmount,
  }) {
    if (sellAmount <= 0) return (modalReduced: 0, gainOrLoss: 0);
    int modalReduced;
    if (marketValueBefore > 0 && modalBefore > 0) {
      modalReduced = ((modalBefore * sellAmount) / marketValueBefore).round();
      if (modalReduced > modalBefore) modalReduced = modalBefore;
      if (modalReduced < 0) modalReduced = 0;
    } else {
      modalReduced = sellAmount > modalBefore ? modalBefore : sellAmount;
    }
    final gainOrLoss = sellAmount - modalReduced;
    return (modalReduced: modalReduced, gainOrLoss: gainOrLoss);
  }

  /// Jual / tarik aset investasi ke dompet.
  /// - Untung (sellAmount >= modalReduced): Transfer modalReduced ke dompet + Pemasukan 'Hasil investasi' sebesar selisihnya.
  /// - Rugi (sellAmount < modalReduced): Transfer sellAmount ke dompet + Pengeluaran 'Biaya investasi' di akun aset sebesar rugi terealisasi.
  Future<({int modalReduced, int gainOrLoss})> sellInvestment({
    required String assetId,
    required String toWalletId,
    required int sellAmount,
    required DateTime tanggal,
    double? sellQuantity,
    String? note,
  }) async {
    if (sellAmount <= 0) {
      throw ArgumentError('Nominal jual harus lebih dari 0.');
    }

    final portfolio = await getPortfolioSummary();
    final item = portfolio.items.firstWhere(
      (e) => e.account.id == assetId,
      orElse: () => throw StateError('Aset investasi tidak ditemukan.'),
    );

    final preview = previewSell(
      modalBefore: item.modal,
      marketValueBefore: item.marketValue,
      sellAmount: sellAmount,
    );

    final db = await LocalDb.instance.database;
    final nowStr = DateTime.now().toIso8601String();
    final dateStr = DateTime(tanggal.year, tanggal.month, tanggal.day)
        .toIso8601String()
        .split('T')
        .first;
    const uuid = Uuid();

    await db.transaction((txn) async {
      if (preview.gainOrLoss >= 0) {
        if (preview.modalReduced > 0) {
          await txn.insert('transactions', {
            'id': uuid.v4(),
            'tanggal': dateStr,
            'kind': 'transfer',
            'amount': preview.modalReduced,
            'account_id': assetId,
            'to_account_id': toWalletId,
            'pool': 'utama',
            'to_pool': 'utama',
            'activity': 'pribadi',
            'category': 'Transfer',
            'status': 'cleared',
            'note': note ?? 'Penarikan modal investasi',
            'created_at': nowStr,
            'updated_at': nowStr,
            'deleted_at': null,
            'is_synced': 0,
          });
        }
        if (preview.gainOrLoss > 0) {
          await txn.insert('transactions', {
            'id': uuid.v4(),
            'tanggal': dateStr,
            'kind': 'income',
            'amount': preview.gainOrLoss,
            'account_id': toWalletId,
            'pool': 'utama',
            'activity': 'pribadi',
            'category': kInvestmentIncomeCategory,
            'status': 'cleared',
            'note': note ?? 'Keuntungan jual investasi (${item.account.name})',
            'created_at': nowStr,
            'updated_at': nowStr,
            'deleted_at': null,
            'is_synced': 0,
          });
        }
      } else {
        await txn.insert('transactions', {
          'id': uuid.v4(),
          'tanggal': dateStr,
          'kind': 'transfer',
          'amount': sellAmount,
          'account_id': assetId,
          'to_account_id': toWalletId,
          'pool': 'utama',
          'to_pool': 'utama',
          'activity': 'pribadi',
          'category': 'Transfer',
          'status': 'cleared',
          'note': note ?? 'Penarikan investasi (rugi)',
          'created_at': nowStr,
          'updated_at': nowStr,
          'deleted_at': null,
          'is_synced': 0,
        });
        final realizedLoss = -preview.gainOrLoss;
        if (realizedLoss > 0) {
          await txn.insert('transactions', {
            'id': uuid.v4(),
            'tanggal': dateStr,
            'kind': 'expense',
            'amount': realizedLoss,
            'account_id': assetId,
            'pool': 'utama',
            'activity': 'pribadi',
            'category': kInvestmentExpenseCategory,
            'status': 'cleared',
            'note': note ?? 'Rugi terealisasi jual investasi (${item.account.name})',
            'created_at': nowStr,
            'updated_at': nowStr,
            'deleted_at': null,
            'is_synced': 0,
          });
        }
      }

      if (sellQuantity != null && sellQuantity > 0) {
        final assetRows = await txn.query(
          'accounts',
          columns: ['quantity'],
          where: 'id = ?',
          whereArgs: [assetId],
          limit: 1,
        );
        final oldQty = assetRows.isNotEmpty
            ? ((assetRows.first['quantity'] as num?)?.toDouble() ?? 0.0)
            : 0.0;
        final nextQty = (oldQty - sellQuantity).clamp(0.0, double.infinity);
        await txn.update(
          'accounts',
          {
            'quantity': nextQty,
            'updated_at': nowStr,
            'is_synced': 0,
          },
          where: 'id = ?',
          whereArgs: [assetId],
        );
      }
    });

    Future.microtask(() => SyncService.sync());
    return preview;
  }

  /// Catat dividen/bunga ('Hasil investasi') atau biaya/fee/pajak ('Biaya investasi').
  Future<void> recordFeeOrDividend({
    required String accountId,
    required bool isIncome,
    required int amount,
    required DateTime tanggal,
    String? note,
  }) async {
    if (amount <= 0) {
      throw ArgumentError('Nominal harus lebih dari 0.');
    }
    final db = await LocalDb.instance.database;
    final nowStr = DateTime.now().toIso8601String();
    final dateStr = DateTime(tanggal.year, tanggal.month, tanggal.day)
        .toIso8601String()
        .split('T')
        .first;

    await db.insert('transactions', {
      'id': const Uuid().v4(),
      'tanggal': dateStr,
      'kind': isIncome ? 'income' : 'expense',
      'amount': amount,
      'account_id': accountId,
      'pool': 'utama',
      'activity': 'pribadi',
      'category':
          isIncome ? kInvestmentIncomeCategory : kInvestmentExpenseCategory,
      'status': 'cleared',
      'note': note ?? (isIncome ? 'Dividen / bunga investasi' : 'Biaya investasi'),
      'created_at': nowStr,
      'updated_at': nowStr,
      'deleted_at': null,
      'is_synced': 0,
    });

    Future.microtask(() => SyncService.sync());
  }

  static const String _correctionLogKey = 'investment_correction_logs_v1';

  /// Koreksi data aset tanpa mengubah saldo dompet apa pun.
  Future<void> correctAssetData({
    required String assetId,
    required String name,
    String? subtype,
    String? platform,
    double? quantity,
    required int openingBalance,
    String? reason,
  }) async {
    final trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Nama aset wajib diisi.');
    }
    final db = await LocalDb.instance.database;
    final rows = await db.query(
      'accounts',
      where: 'id = ?',
      whereArgs: [assetId],
      limit: 1,
    );
    if (rows.isEmpty) {
      throw StateError('Aset tidak ditemukan.');
    }
    final oldAcc = Account.fromMap(rows.first);
    if (!isSubtypeUnitConsistent(subtype: subtype, unit: oldAcc.unit)) {
      throw ArgumentError(
        'Satuan gram hanya cocok untuk jenis Emas / Logam.',
      );
    }

    final nowStr = DateTime.now().toIso8601String();
    await db.update(
      'accounts',
      {
        'name': trimmedName,
        'subtype': subtype?.trim().isEmpty == true ? null : subtype?.trim(),
        'platform': platform?.trim().isEmpty == true ? null : platform?.trim(),
        'quantity': quantity,
        'opening_balance': openingBalance,
        'updated_at': nowStr,
        'is_synced': 0,
      },
      where: 'id = ?',
      whereArgs: [assetId],
    );

    // Simpan log koreksi lokal (tanpa mengubah skema database).
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_correctionLogKey);
    final List<dynamic> logs =
        raw != null && raw.isNotEmpty ? (jsonDecode(raw) as List<dynamic>) : [];
    logs.add({
      'id': const Uuid().v4(),
      'account_id': assetId,
      'created_at': nowStr,
      'old_name': oldAcc.name,
      'new_name': trimmedName,
      'old_subtype': oldAcc.subtype,
      'new_subtype': subtype?.trim(),
      'old_platform': oldAcc.platform,
      'new_platform': platform?.trim(),
      'old_quantity': oldAcc.quantity,
      'new_quantity': quantity,
      'old_opening_balance': oldAcc.openingBalance,
      'new_opening_balance': openingBalance,
      'reason': reason?.trim().isEmpty == true ? 'Koreksi data aset' : reason?.trim(),
    });
    await prefs.setString(_correctionLogKey, jsonEncode(logs));

    Future.microtask(() => SyncService.sync());
  }

  /// Riwayat kronologis satu daftar untuk Layar Detail Aset (pembelian, penjualan, pembaruan harga, koreksi).
  Future<List<InvestmentHistoryItem>> getAssetHistory(String accountId) async {
    final db = await LocalDb.instance.database;
    final items = <InvestmentHistoryItem>[];

    final txRows = await db.query(
      'transactions',
      where: '(account_id = ? OR to_account_id = ?) AND deleted_at IS NULL',
      whereArgs: [accountId, accountId],
      orderBy: 'tanggal DESC, created_at DESC',
    );
    for (final r in txRows) {
      final id = r['id'] as String;
      final kind = r['kind'] as String;
      final amount = (r['amount'] as num).toInt();
      final date = DateTime.tryParse(r['tanggal'] as String) ?? DateTime.now();
      final createdAt =
          DateTime.tryParse(r['created_at'] as String? ?? '') ?? date;
      final note = (r['note'] as String?)?.trim();
      final fromId = r['account_id'] as String?;
      final toId = r['to_account_id'] as String?;

      if (kind == 'transfer' && toId == accountId) {
        items.add(InvestmentHistoryItem(
          id: id,
          kind: InvestmentHistoryKind.buy,
          date: date,
          createdAt: createdAt,
          title: 'Beli / Top Up',
          subtitle: note?.isNotEmpty == true ? note! : 'Masuk dari dompet',
          amount: amount,
        ));
      } else if (kind == 'transfer' && fromId == accountId) {
        items.add(InvestmentHistoryItem(
          id: id,
          kind: InvestmentHistoryKind.sell,
          date: date,
          createdAt: createdAt,
          title: 'Jual / Cairkan',
          subtitle: note?.isNotEmpty == true ? note! : 'Keluar ke dompet',
          amount: amount,
        ));
      } else if (kind == 'income') {
        items.add(InvestmentHistoryItem(
          id: id,
          kind: InvestmentHistoryKind.income,
          date: date,
          createdAt: createdAt,
          title: (r['category'] as String?) ?? 'Hasil investasi',
          subtitle: note?.isNotEmpty == true ? note! : 'Pemasukan aset',
          amount: amount,
        ));
      } else if (kind == 'expense') {
        items.add(InvestmentHistoryItem(
          id: id,
          kind: InvestmentHistoryKind.expense,
          date: date,
          createdAt: createdAt,
          title: (r['category'] as String?) ?? 'Biaya investasi',
          subtitle: note?.isNotEmpty == true ? note! : 'Pengeluaran aset',
          amount: amount,
        ));
      }
    }

    final valuations = await getValuations(accountId);
    for (final v in valuations) {
      final subtitleParts = <String>[
        if (v.unitPrice != null) 'Harga unit: ${v.unitPrice}',
        if (v.quantity != null) 'Unit: ${v.quantity}',
        if (v.note != null && v.note!.trim().isNotEmpty) v.note!.trim(),
      ];
      items.add(InvestmentHistoryItem(
        id: v.id,
        kind: InvestmentHistoryKind.valuation,
        date: v.date,
        createdAt: v.createdAt,
        title: 'Perbarui Harga',
        subtitle:
            subtitleParts.isEmpty ? 'Valuasi pasar' : subtitleParts.join(' • '),
        amount: v.value,
      ));
    }

    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_correctionLogKey);
    if (raw != null && raw.isNotEmpty) {
      final logs = jsonDecode(raw) as List<dynamic>;
      for (final entry in logs) {
        final m = Map<String, dynamic>.from(entry as Map);
        if (m['account_id'] != accountId) continue;
        final createdAt =
            DateTime.tryParse(m['created_at'] as String? ?? '') ??
                DateTime.now();
        items.add(InvestmentHistoryItem(
          id: m['id'] as String? ?? createdAt.toIso8601String(),
          kind: InvestmentHistoryKind.correction,
          date: DateTime(createdAt.year, createdAt.month, createdAt.day),
          createdAt: createdAt,
          title: 'Koreksi Data',
          subtitle: (m['reason'] as String?) ?? 'Koreksi data aset',
          canSoftDelete: false,
        ));
      }
    }

    items.sort((a, b) {
      final d = b.date.compareTo(a.date);
      if (d != 0) return d;
      return b.createdAt.compareTo(a.createdAt);
    });
    return items;
  }

  Future<void> softDeleteValuation(String valuationId) async {
    final db = await LocalDb.instance.database;
    final nowStr = DateTime.now().toIso8601String();
    await db.update(
      'asset_valuations',
      {
        'deleted_at': nowStr,
        'updated_at': nowStr,
        'is_synced': 0,
      },
      where: 'id = ?',
      whereArgs: [valuationId],
    );
    Future.microtask(() => SyncService.sync());
  }

  Future<void> softDeleteHistoryItem(InvestmentHistoryItem item) async {
    if (!item.canSoftDelete) return;
    if (item.kind == InvestmentHistoryKind.valuation) {
      await softDeleteValuation(item.id);
    } else {
      await _ledgerService.softDeleteTransaction(item.id);
    }
  }
}
