import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../models/debt.dart';
import 'local_db.dart';
import 'sync_service.dart';

class DebtSummaryInfo {
  final int totalOwed;
  final int totalRemaining;
  final int activeDebtCount;

  const DebtSummaryInfo({
    required this.totalOwed,
    required this.totalRemaining,
    required this.activeDebtCount,
  });
}

class DebtService {
  Future<List<Debt>> getDebts({bool activeOnly = false}) async {
    final db = await LocalDb.instance.database;
    final where = activeOnly
        ? "deleted_at IS NULL AND status = 'active'"
        : 'deleted_at IS NULL';
    final rows = await db.query('debts', where: where, orderBy: 'created_at DESC');

    final result = <Debt>[];
    for (final r in rows) {
      final debtId = r['id'] as String;
      final remaining = await calculateRemainingOwed(debtId, (r['total_owed'] as num).toInt());
      result.add(Debt.fromMap(r, remaining: remaining));
    }
    return result;
  }

  Future<int> calculateRemainingOwed(String debtId, int totalOwed) async {
    final db = await LocalDb.instance.database;
    final entries = await db.query(
      'debt_entries',
      where: 'debt_id = ? AND deleted_at IS NULL',
      whereArgs: [debtId],
    );

    int totalCharges = 0;
    int totalPayments = 0;
    int totalAdjustments = 0;

    for (final e in entries) {
      final type = e['entry_type'] as String;
      final amount = (e['amount'] as num).toInt();
      final dir = (e['direction'] as num?)?.toInt() ?? 1;

      if (type == 'charge') {
        totalCharges += amount;
      } else if (type == 'payment') {
        totalPayments += amount;
      } else if (type == 'adjustment') {
        totalAdjustments += (amount * dir);
      }
    }

    final remaining = totalOwed + totalCharges - totalPayments + totalAdjustments;
    return remaining < 0 ? 0 : remaining;
  }

  Future<DebtSummaryInfo> getDebtSummary() async {
    final debts = await getDebts(activeOnly: true);
    int totalOwed = 0;
    int totalRemaining = 0;

    for (final d in debts) {
      totalOwed += d.totalOwed;
      totalRemaining += d.remainingOwed;
    }

    return DebtSummaryInfo(
      totalOwed: totalOwed,
      totalRemaining: totalRemaining,
      activeDebtCount: debts.length,
    );
  }

  Future<void> saveDebt(Debt debt) async {
    final db = await LocalDb.instance.database;
    final existing = await db.query('debts', where: 'id = ?', whereArgs: [debt.id]);
    final now = DateTime.now().toIso8601String();
    final data = debt.toMap()
      ..['updated_at'] = now
      ..['is_synced'] = 0;

    if (existing.isEmpty) {
      await db.insert('debts', data);
    } else {
      await db.update('debts', data, where: 'id = ?', whereArgs: [debt.id]);
    }
    Future.microtask(() => SyncService.sync());
  }

  /// Membayar hutang secara ATOMIK:
  /// 1. Kurangi saldo sumber di ledger (transactions).
  /// 2. Catat debt_entries (payment) menautkan transaction_id.
  /// 3. Periksa bila lunas, ubah status hutang jadi 'paid'.
  Future<void> payDebt({
    required String debtId,
    required int amount,
    required String sourceAccountId,
    required DateTime date,
    String? note,
  }) async {
    if (amount <= 0) throw ArgumentError('Nominal pembayaran harus lebih dari 0.');

    final db = await LocalDb.instance.database;
    final nowStr = DateTime.now().toIso8601String();
    final dateStr = date.toIso8601String().split('T').first;
    final txId = const Uuid().v4();
    final entryId = const Uuid().v4();

    await db.transaction((txn) async {
      // 1. Catat transaksi pengeluaran di rekening sumber (kategori sistem 'Pembayaran hutang')
      await txn.insert('transactions', {
        'id': txId,
        'tanggal': dateStr,
        'kind': 'expense',
        'amount': amount,
        'account_id': sourceAccountId,
        'pool': 'utama',
        'activity': 'pribadi',
        'category': 'Pembayaran hutang',
        'status': 'cleared',
        'note': note ?? 'Pembayaran hutang',
        'created_at': nowStr,
        'updated_at': nowStr,
        'is_synced': 0,
      });

      // 2. Catat debt entry payment
      await txn.insert('debt_entries', {
        'id': entryId,
        'debt_id': debtId,
        'entry_type': 'payment',
        'amount': amount,
        'direction': 1,
        'entry_date': dateStr,
        'transaction_id': txId,
        'note': note,
        'created_at': nowStr,
        'updated_at': nowStr,
        'is_synced': 0,
      });

      // 3. Cek sisa hutang
      final debtRows = await txn.query('debts', where: 'id = ?', whereArgs: [debtId]);
      if (debtRows.isNotEmpty) {
        final totalOwed = (debtRows.first['total_owed'] as num).toInt();
        final entries = await txn.query(
          'debt_entries',
          where: 'debt_id = ? AND deleted_at IS NULL',
          whereArgs: [debtId],
        );
        int totalPaid = 0;
        for (final e in entries) {
          if (e['entry_type'] == 'payment') {
            totalPaid += (e['amount'] as num).toInt();
          }
        }
        if (totalPaid >= totalOwed) {
          await txn.update(
            'debts',
            {'status': 'paid', 'updated_at': nowStr, 'is_synced': 0},
            where: 'id = ?',
            whereArgs: [debtId],
          );
        }
      }
    });

    Future.microtask(() => SyncService.sync());
  }

  /// Menghapus pembayaran: soft-delete pada debt_entries DAN transaksi ledger tertaut
  Future<void> deletePaymentEntry(String entryId) async {
    final db = await LocalDb.instance.database;
    final nowStr = DateTime.now().toIso8601String();

    await db.transaction((txn) async {
      final rows = await txn.query('debt_entries', where: 'id = ?', whereArgs: [entryId]);
      if (rows.isEmpty) return;

      final txId = rows.first['transaction_id'] as String?;
      await txn.update(
        'debt_entries',
        {'deleted_at': nowStr, 'updated_at': nowStr, 'is_synced': 0},
        where: 'id = ?',
        whereArgs: [entryId],
      );

      if (txId != null) {
        await txn.update(
          'transactions',
          {'deleted_at': nowStr, 'updated_at': nowStr, 'is_synced': 0},
          where: 'id = ?',
          whereArgs: [txId],
        );
      }
    });

    Future.microtask(() => SyncService.sync());
  }
}
