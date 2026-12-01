import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../models/cash_audit.dart';
import '../providers/finance_providers.dart';
import 'home_screen.dart' show currency;

/// Layar Audit Kas (pengganti Rekap Harian / petty cash — Keputusan 1 Des 2026 malam).
/// Pemilik menghitung uang fisik per pecahan Rupiah dan membandingkannya dengan
/// saldo dompet Tunai (`wallet_key = 'cash'`) di ledger. Tidak wajib harian.
class CashAuditScreen extends ConsumerStatefulWidget {
  const CashAuditScreen({super.key});

  @override
  ConsumerState<CashAuditScreen> createState() => _CashAuditScreenState();
}

class _CashAuditScreenState extends ConsumerState<CashAuditScreen> {
  final Map<int, TextEditingController> _controllers = {};
  final TextEditingController _noteController = TextEditingController();
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    for (final denom in kRupiahDenominations) {
      _controllers[denom] = TextEditingController(text: '');
    }
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    _noteController.dispose();
    super.dispose();
  }

  Map<int, int> _currentCounts() {
    final map = <int, int>{};
    for (final denom in kRupiahDenominations) {
      final raw = _controllers[denom]?.text.trim() ?? '';
      final qty = int.tryParse(raw) ?? 0;
      if (qty > 0) {
        map[denom] = qty;
      }
    }
    return map;
  }

  int _physicalTotal() => CashAudit.computePhysicalTotal(_currentCounts());

  void _stepDenom(int denom, int delta) {
    final c = _controllers[denom]!;
    final current = int.tryParse(c.text.trim()) ?? 0;
    final next = (current + delta).clamp(0, 99999);
    setState(() {
      c.text = next == 0 ? '' : next.toString();
    });
  }

  void _resetCounts() {
    setState(() {
      for (final c in _controllers.values) {
        c.clear();
      }
      _noteController.clear();
    });
  }

  Future<void> _submitAudit({
    required int ledgerBalance,
    required int physicalTotal,
  }) async {
    final diff = physicalTotal - ledgerBalance;
    if (diff != 0) {
      final directionLabel = diff > 0 ? 'Pemasukan' : 'Pengeluaran';
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Catat Selisih Kas?'),
          content: Text(
            'Hitungan fisik (${currency.format(physicalTotal)}) berbeda dengan saldo Tunai di ledger (${currency.format(ledgerBalance)}).\n\n'
            'Aplikasi akan membuat 1 transaksi $directionLabel kategori "Selisih kas" sebesar ${currency.format(diff.abs())} pada dompet Tunai agar saldo ledger sesuai fisik, tanpa menimpa riwayat atau saldo awal.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2E7D32),
                foregroundColor: Colors.white,
              ),
              child: const Text('Catat Selisih'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }

    setState(() => _isSaving = true);
    try {
      final service = ref.read(cashAuditServiceProvider);
      final saved = await service.saveAudit(
        counts: _currentCounts(),
        note: _noteController.text,
      );

      ref.invalidate(cashWalletSnapshotProvider);
      ref.invalidate(cashAuditsProvider);
      ref.invalidate(accountBalancesProvider);
      ref.invalidate(dashboardLedgerProvider);
      ref.invalidate(monthSummaryProvider);
      ref.invalidate(transactionsProvider);
      ref.invalidate(goalsProvider);
      ref.invalidate(syncStatusProvider);

      _resetCounts();

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            saved.isMatched
                ? 'Audit Kas tersimpan (Cocok). Tidak ada transaksi penyesuaian dibuat.'
                : 'Selisih kas sebesar ${currency.format(saved.diff.abs())} berhasil dicatat ke dompet Tunai.',
          ),
          backgroundColor: const Color(0xFF2E7D32),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal menyimpan Audit Kas: $e'),
          backgroundColor: Colors.red,
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cashAsync = ref.watch(cashWalletSnapshotProvider);
    final historyAsync = ref.watch(cashAuditsProvider);
    final physical = _physicalTotal();

    return RefreshIndicator(
      onRefresh: () async {
        ref.invalidate(cashWalletSnapshotProvider);
        ref.invalidate(cashAuditsProvider);
        ref.invalidate(accountBalancesProvider);
      },
      child: ListView(
        padding: const EdgeInsets.all(16),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          // Header info
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFFF0FDF4),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: const Color(0xFFBBF7D0)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.fact_check_outlined,
                    color: Color(0xFF15803D), size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Hitung uang tunai fisik kapan saja Anda mau. Saldo Tunai diambil otomatis dari ledger (tidak diketik manual).',
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.green.shade900,
                      height: 1.35,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Comparison Card
          cashAsync.when(
            loading: () => const Card(
              child: Padding(
                padding: EdgeInsets.all(20),
                child: Center(child: CircularProgressIndicator()),
              ),
            ),
            error: (err, _) => Card(
              color: Colors.red.shade50,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text('Gagal memuat saldo Tunai: $err'),
              ),
            ),
            data: (cash) {
              if (cash == null) {
                return Card(
                  color: Colors.amber.shade50,
                  child: const Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Dompet Tunai (wallet_key: cash) belum ditemukan di akun Anda. Tambahkan atau aktifkan dompet Tunai terlebih dahulu di tab Keuangan.',
                    ),
                  ),
                );
              }

              final ledger = cash.balance;
              final diff = physical - ledger;
              final isMatched = diff == 0;
              final diffColor = isMatched
                  ? const Color(0xFF15803D)
                  : (diff > 0
                      ? const Color(0xFF1D4ED8)
                      : const Color(0xFFDC2626));
              final diffLabel = isMatched
                  ? 'Cocok (Rp 0)'
                  : (diff > 0
                      ? '+${currency.format(diff)} (Lebih)'
                      : '-${currency.format(diff.abs())} (Kurang)');

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: Colors.grey.shade200),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.03),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Saldo ${cash.name} (Ledger)',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey.shade600,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  currency.format(ledger),
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                              ],
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  'Total Uang Fisik',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: Colors.grey.shade600,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  currency.format(physical),
                                  style: const TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: Color(0xFF2E7D32),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const Divider(height: 22),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text(
                              'Selisih (Fisik − Ledger)',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 5),
                              decoration: BoxDecoration(
                                color: diffColor.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                diffLabel,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                  color: diffColor,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Pecahan Rupiah
                  Card(
                    elevation: 1,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text(
                                'Hitung Pecahan Uang',
                                style: TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                              TextButton.icon(
                                onPressed: _resetCounts,
                                icon: const Icon(Icons.clear_all, size: 16),
                                label: const Text('Reset'),
                              ),
                            ],
                          ),
                          const Divider(height: 8),
                          ...kRupiahDenominations.map((denom) {
                            final controller = _controllers[denom]!;
                            final qty =
                                int.tryParse(controller.text.trim()) ?? 0;
                            final subtotal = denom * qty;
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 5),
                              child: Row(
                                children: [
                                  SizedBox(
                                    width: 96,
                                    child: Text(
                                      currency.format(denom),
                                      style: const TextStyle(
                                        fontWeight: FontWeight.w600,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(
                                        Icons.remove_circle_outline,
                                        size: 22),
                                    color: Colors.grey.shade600,
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                        minWidth: 32, minHeight: 32),
                                    onPressed: () => _stepDenom(denom, -1),
                                  ),
                                  SizedBox(
                                    width: 58,
                                    child: TextField(
                                      controller: controller,
                                      textAlign: TextAlign.center,
                                      keyboardType: TextInputType.number,
                                      inputFormatters: [
                                        FilteringTextInputFormatter.digitsOnly,
                                      ],
                                      decoration: InputDecoration(
                                        hintText: '0',
                                        isDense: true,
                                        contentPadding:
                                            const EdgeInsets.symmetric(
                                                horizontal: 6, vertical: 8),
                                        border: OutlineInputBorder(
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                      ),
                                      onChanged: (_) => setState(() {}),
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.add_circle_outline,
                                        size: 22),
                                    color: const Color(0xFF2E7D32),
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(
                                        minWidth: 32, minHeight: 32),
                                    onPressed: () => _stepDenom(denom, 1),
                                  ),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      subtotal > 0
                                          ? currency.format(subtotal)
                                          : '-',
                                      textAlign: TextAlign.right,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: subtotal > 0
                                            ? FontWeight.w600
                                            : FontWeight.normal,
                                        color: subtotal > 0
                                            ? Colors.black87
                                            : Colors.grey.shade400,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),

                  // Note
                  TextField(
                    controller: _noteController,
                    decoration: InputDecoration(
                      labelText: 'Catatan Audit (Opsional)',
                      hintText: isMatched
                          ? 'Misal: cek dompet sore'
                          : 'Misal: lupa catat jajan / kembalian',
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      filled: true,
                      fillColor: Colors.white,
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Action button
                  SizedBox(
                    height: 48,
                    child: ElevatedButton.icon(
                      onPressed: _isSaving
                          ? null
                          : () => _submitAudit(
                                ledgerBalance: ledger,
                                physicalTotal: physical,
                              ),
                      icon: _isSaving
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.white,
                              ),
                            )
                          : Icon(isMatched
                              ? Icons.check_circle_outline
                              : Icons.edit_note),
                      label: Text(
                        isMatched
                            ? 'Simpan Audit (Cocok)'
                            : 'Catat Selisih (${diff > 0 ? '+' : '-'}${currency.format(diff.abs())})',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: isMatched
                            ? const Color(0xFF2E7D32)
                            : const Color(0xFFD97706),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),

          const SizedBox(height: 24),

          // Riwayat Audit Kas
          const Text(
            'Riwayat Audit Kas',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 10),
          historyAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (err, _) => Text('Gagal memuat riwayat: $err'),
            data: (audits) {
              if (audits.isEmpty) {
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Center(
                      child: Text(
                        'Belum ada riwayat Audit Kas.',
                        style: TextStyle(color: Colors.grey.shade600),
                      ),
                    ),
                  ),
                );
              }
              final fmtDate = DateFormat('EEE, d MMM yyyy', 'id_ID');
              return Column(
                children: audits.map((a) {
                  final badgeColor = a.isMatched
                      ? const Color(0xFF15803D)
                      : const Color(0xFFD97706);
                  return Card(
                    margin: const EdgeInsets.only(bottom: 10),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                fmtDate.format(a.tanggal),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 3),
                                decoration: BoxDecoration(
                                  color: badgeColor.withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  a.isMatched ? 'Cocok' : 'Disesuaikan',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: badgeColor,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Fisik: ${currency.format(a.physicalTotal)}',
                                style: const TextStyle(fontSize: 12),
                              ),
                              Text(
                                'Ledger: ${currency.format(a.ledgerTotal)}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey.shade700,
                                ),
                              ),
                              Text(
                                a.diff == 0
                                    ? 'Selisih: Rp 0'
                                    : 'Selisih: ${a.diff > 0 ? '+' : '-'}${currency.format(a.diff.abs())}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: a.diff == 0
                                      ? Colors.green.shade700
                                      : (a.diff > 0
                                          ? Colors.blue.shade700
                                          : Colors.red.shade700),
                                ),
                              ),
                            ],
                          ),
                          if (a.note != null && a.note!.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              a.note!,
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.grey.shade600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
          const SizedBox(height: 32),
        ],
      ),
    );
  }
}
