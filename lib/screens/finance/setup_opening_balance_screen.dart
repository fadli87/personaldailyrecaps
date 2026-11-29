import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../models/account.dart';
import '../../providers/finance_providers.dart';

class SetupOpeningBalanceScreen extends ConsumerStatefulWidget {
  const SetupOpeningBalanceScreen({super.key});

  @override
  ConsumerState<SetupOpeningBalanceScreen> createState() =>
      _SetupOpeningBalanceScreenState();
}

class _SetupOpeningBalanceScreenState
    extends ConsumerState<SetupOpeningBalanceScreen> {
  final _currency =
      NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);
  final Map<String, TextEditingController> _controllers = {};
  DateTime _selectedDate = DateTime.now();
  bool _isLoading = false;

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  int _calculateTotal(List<Account> accounts) {
    int total = 0;
    for (final acc in accounts) {
      final ctrl = _controllers[acc.id];
      if (ctrl != null) {
        final val = int.tryParse(ctrl.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
        total += val;
      } else {
        total += acc.openingBalance;
      }
    }
    return total;
  }

  Future<void> _lockBalances(List<Account> accounts) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Kunci Saldo Awal?',
            style: TextStyle(fontWeight: FontWeight.bold)),
        content: const Text(
          'PERINGATAN:\nSetelah dikunci, saldo awal di seluruh dompet TIDAK DAPAT DIUBAH LAGI.\n\n'
          'Pastikan total saldo awal sudah cocok persis dengan saldo fisik/aplikasi bank Anda saat ini.\n'
          'Selisih di kemudian hari hanya dapat diperbaiki melalui transaksi penyesuaian saldo (rekonsiliasi).',
          style: TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF2E7D32),
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Ya, Kunci Permanen'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    setState(() => _isLoading = true);
    try {
      final ledgerService = ref.read(ledgerServiceProvider);
      final openingBalances = <String, int>{};

      for (final acc in accounts) {
        final ctrl = _controllers[acc.id];
        final val = ctrl != null
            ? (int.tryParse(ctrl.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
            : acc.openingBalance;
        openingBalances[acc.id] = val;
      }

      await ledgerService.lockOpeningBalances(openingBalances, _selectedDate);

      ref.invalidate(accountsProvider);
      ref.invalidate(accountBalancesProvider);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Saldo awal berhasil dikunci permanen!'),
            backgroundColor: Color(0xFF2E7D32),
          ),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal mengunci saldo awal: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accountsAsync = ref.watch(accountsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Setup Saldo Awal',
            style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 1,
      ),
      body: accountsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, _) => Center(child: Text('Error: $err')),
        data: (accounts) {
          final activeAccounts = accounts.where((a) => a.isActive).toList();
          final bool isAnyLocked =
              activeAccounts.any((a) => a.isOpeningLocked);

          for (final acc in activeAccounts) {
            _controllers.putIfAbsent(
              acc.id,
              () => TextEditingController(
                text: acc.openingBalance.toString(),
              ),
            );
          }

          final total = _calculateTotal(activeAccounts);

          return Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                color: isAnyLocked ? Colors.amber.shade50 : Colors.blue.shade50,
                child: Row(
                  children: [
                    Icon(
                      isAnyLocked ? Icons.lock : Icons.info_outline,
                      color: isAnyLocked ? Colors.amber.shade800 : Colors.blue,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        isAnyLocked
                            ? 'Saldo awal telah TERKUNCI. Selisih hanya dapat diperbaiki via Penyesuaian Saldo.'
                            : 'Masukkan saldo awal masing-masing dompet/rekening saat ini, lalu tekan "Kunci Saldo Awal".',
                        style: TextStyle(
                          fontSize: 12,
                          color: isAnyLocked
                              ? Colors.amber.shade900
                              : Colors.blue.shade900,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: activeAccounts.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 12),
                  itemBuilder: (ctx, i) {
                    final acc = activeAccounts[i];
                    final ctrl = _controllers[acc.id]!;
                    final isLocked = acc.isOpeningLocked;

                    return Card(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      elevation: 1,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    acc.name,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    acc.kindText,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: Colors.grey.shade600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 3,
                              child: TextField(
                                controller: ctrl,
                                enabled: !isLocked,
                                keyboardType: TextInputType.number,
                                textAlign: TextAlign.right,
                                decoration: InputDecoration(
                                  isDense: true,
                                  prefixText: 'Rp ',
                                  border: const OutlineInputBorder(),
                                  suffixIcon: isLocked
                                      ? const Icon(Icons.lock,
                                          size: 16, color: Colors.grey)
                                      : null,
                                ),
                                onChanged: (_) => setState(() {}),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
              // Bottom Bar: Total dan Tombol Kunci
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withOpacity(0.05),
                      blurRadius: 10,
                      offset: const Offset(0, -4),
                    ),
                  ],
                ),
                child: SafeArea(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text(
                            'Total Saldo Semua Dompet:',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF64748B),
                            ),
                          ),
                          Text(
                            _currency.format(total),
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF0F172A),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: isAnyLocked
                                ? Colors.grey
                                : const Color(0xFF2E7D32),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          icon: Icon(
                            isAnyLocked ? Icons.lock : Icons.lock_outline,
                            size: 20,
                          ),
                          label: Text(
                            isAnyLocked
                                ? 'Saldo Awal Terkunci'
                                : 'Kunci Saldo Awal',
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                          ),
                          onPressed: (isAnyLocked || _isLoading)
                              ? null
                              : () => _lockBalances(activeAccounts),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
