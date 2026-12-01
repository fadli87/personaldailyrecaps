import 'package:uuid/uuid.dart';
import '../logic/ledger_math.dart';
import '../models/cash_audit.dart';
import '../models/wallet_keys.dart';
import 'local_db.dart';
import 'sync_service.dart';

/// Layanan Audit Kas (Keputusan Pemilik 1 Des 2026 malam):
/// - Membaca saldo dompet Tunai (`wallet_key = 'cash'`) dari ledger (tidak pernah diketik manual).
/// - Bila cocok (diff == 0): simpan riwayat status 'matched', TANPA membuat transaksi ledger.
/// - Bila selisih (diff != 0): secara atomik membuat 1 transaksi ledger kategori 'Selisih kas'
///   pada dompet Tunai dan menyimpan riwayat status 'adjusted' dengan transaction_id.
///   Tidak pernah menimpa opening_balance atau riwayat transaksi sebelumnya.
class CashAuditService {
  static const _uuid = Uuid();

  /// Mengambil info akun & saldo dompet Tunai (`wallet_key = 'cash'`) langsung dari `v_account_balance`.
  /// Mengembalikan null bila dompet Tunai belum dibuat.
  Future<({String accountId, String name, int balance})?>
      getCashWalletSnapshot() async {
    final db = await LocalDb.instance.database;
    final rows = await db.rawQuery(
      'SELECT account_id, name, balance FROM v_account_balance WHERE wallet_key = ? LIMIT 1',
      [WalletKeys.cash],
    );
    if (rows.isEmpty) return null;
    final r = rows.first;
    return (
      accountId: r['account_id'] as String,
      name: r['name'] as String,
      balance: (r['balance'] as num?)?.toInt() ?? 0,
    );
  }

  /// Menyimpan hasil Audit Kas.
  /// - [counts]: jumlah lembar/koin per pecahan rupiah.
  /// - [tanggal]: tanggal audit (default hari ini).
  /// - [note]: catatan opsional.
  /// - [triggerSync]: apakah langsung memicu SyncService.sync() setelah simpan.
  Future<CashAudit> saveAudit({
    required Map<int, int> counts,
    DateTime? tanggal,
    String? note,
    bool triggerSync = true,
  }) async {
    final cashWallet = await getCashWalletSnapshot();
    if (cashWallet == null) {
      throw StateError(
        'Dompet Tunai (wallet_key: cash) belum ditemukan. Buat/aktifkan dompet Tunai terlebih dahulu.',
      );
    }

    final physicalTotal = CashAudit.computePhysicalTotal(counts);
    final ledgerTotal = cashWallet.balance;
    final diff = physicalTotal - ledgerTotal;

    final now = DateTime.now();
    final auditDate = tanggal ?? now;
    final dateStr = auditDate.toIso8601String().split('T').first;
    final nowIso = now.toIso8601String();
    final auditId = _uuid.v4();
    final cleanedNote =
        (note != null && note.trim().isNotEmpty) ? note.trim() : null;

    final db = await LocalDb.instance.database;
    String? txId;
    final status = diff == 0 ? 'matched' : 'adjusted';

    await db.transaction((txn) async {
      if (diff != 0) {
        txId = _uuid.v4();
        final kind = diff > 0 ? 'income' : 'expense';
        final amount = diff.abs();
        final defaultNote = diff > 0
            ? 'Selisih lebih Audit Kas (Fisik Rp $physicalTotal vs Ledger Rp $ledgerTotal)'
            : 'Selisih kurang Audit Kas (Fisik Rp $physicalTotal vs Ledger Rp $ledgerTotal)';
        final txNote =
            cleanedNote != null ? '$cleanedNote — $defaultNote' : defaultNote;

        await txn.insert('transactions', <String, dynamic>{
          'id': txId,
          'tanggal': dateStr,
          'kind': kind,
          'amount': amount,
          'account_id': cashWallet.accountId,
          'to_account_id': null,
          'pool': 'utama',
          'to_pool': null,
          'activity': 'pribadi',
          'category': kCashDiffCategory,
          'vehicle_id': null,
          'fuel_filling_id': null,
          'source_type': 'cash_audit',
          'source_id': auditId,
          'status': 'cleared',
          'note': txNote,
          'created_at': nowIso,
          'updated_at': nowIso,
          'deleted_at': null,
          'is_synced': 0,
        });
      }

      await txn.insert('cash_audits', <String, dynamic>{
        'id': auditId,
        'tanggal': dateStr,
        'physical_total': physicalTotal,
        'ledger_total': ledgerTotal,
        'diff': diff,
        'status': status,
        'transaction_id': txId,
        'denominations_json': CashAudit.encodeDenominations(counts),
        'note': cleanedNote,
        'created_at': nowIso,
        'updated_at': nowIso,
        'deleted_at': null,
        'is_synced': 0,
      });
    });

    if (triggerSync && txId != null) {
      // Sinkronkan transaksi Selisih kas ke Supabase secara non-blocking
      SyncService.sync().catchError((_) {});
    }

    return CashAudit(
      id: auditId,
      tanggal: DateTime.parse(dateStr),
      physicalTotal: physicalTotal,
      ledgerTotal: ledgerTotal,
      diff: diff,
      status: status,
      transactionId: txId,
      denominations: Map<int, int>.from(counts),
      note: cleanedNote,
      createdAt: DateTime.parse(nowIso),
      updatedAt: DateTime.parse(nowIso),
      isSynced: false,
    );
  }

  /// Daftar riwayat Audit Kas terbaru.
  Future<List<CashAudit>> getAuditHistory({int limit = 50}) async {
    final db = await LocalDb.instance.database;
    final rows = await db.query(
      'cash_audits',
      where: 'deleted_at IS NULL',
      orderBy: 'tanggal DESC, created_at DESC',
      limit: limit,
    );
    return rows.map(CashAudit.fromMap).toList();
  }
}
