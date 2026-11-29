import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../models/debt.dart';
import '../../services/debt_service.dart';
import '../../services/ledger_service.dart';

class DebtDashboardScreen extends StatefulWidget {
  const DebtDashboardScreen({super.key});

  @override
  State<DebtDashboardScreen> createState() => _DebtDashboardScreenState();
}

class _DebtDashboardScreenState extends State<DebtDashboardScreen> {
  final _debtService = DebtService();
  final _ledgerService = LedgerService();
  final _currencyFormat = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);

  bool _isLoading = true;
  List<Debt> _debts = [];
  DebtSummaryInfo? _summary;
  List<AccountBalanceInfo> _accounts = [];

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      final debts = await _debtService.getDebts();
      final summary = await _debtService.getDebtSummary();
      final accounts = await _ledgerService.getAccountBalances();
      setState(() {
        _debts = debts;
        _summary = summary;
        _accounts = accounts;
        _isLoading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal memuat data hutang: $e'), backgroundColor: Colors.red),
        );
      }
    }
  }

  void _showAddDebtDialog() {
    final nameCtrl = TextEditingController();
    final creditorCtrl = TextEditingController();
    final totalOwedCtrl = TextEditingController();
    final installmentCtrl = TextEditingController();
    final dueDayCtrl = TextEditingController();
    final tenorCtrl = TextEditingController();
    DebtKind selectedKind = DebtKind.cicilan;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            top: 20,
            left: 20,
            right: 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Tambah Hutang / Cicilan', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 16),
                DropdownButtonFormField<DebtKind>(
                  initialValue: selectedKind,
                  decoration: const InputDecoration(labelText: 'Jenis Hutang', border: OutlineInputBorder()),
                  items: DebtKind.values.map((k) => DropdownMenuItem(value: k, child: Text(k.label))).toList(),
                  onChanged: (val) {
                    if (val != null) setSheetState(() => selectedKind = val);
                  },
                ),
                const SizedBox(height: 12),
                TextField(controller: nameCtrl, decoration: const InputDecoration(labelText: 'Nama Hutang (misal: Cicilan Motor)', border: OutlineInputBorder())),
                const SizedBox(height: 12),
                TextField(controller: creditorCtrl, decoration: const InputDecoration(labelText: 'Pemberi Pinjaman / Leasing (opsional)', border: OutlineInputBorder())),
                const SizedBox(height: 12),
                TextField(
                  controller: totalOwedCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Total Kewajiban (Rp) *', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: installmentCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Cicilan/Bulan (opsional)', border: OutlineInputBorder()),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: dueDayCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Tgl Jatuh Tempo (1-31)', border: OutlineInputBorder()),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: tenorCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Tenor (Bulan, opsional)', border: OutlineInputBorder()),
                ),
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2E7D32), foregroundColor: Colors.white),
                    onPressed: () async {
                      final name = nameCtrl.text.trim();
                      final owed = int.tryParse(totalOwedCtrl.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
                      if (name.isEmpty || owed <= 0) {
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Nama dan total kewajiban harus diisi!')));
                        return;
                      }
                      final inst = int.tryParse(installmentCtrl.text.replaceAll(RegExp(r'[^0-9]'), ''));
                      final due = int.tryParse(dueDayCtrl.text.trim());
                      final tenor = int.tryParse(tenorCtrl.text.trim());

                      final newDebt = Debt.create(
                        name: name,
                        kind: selectedKind,
                        creditor: creditorCtrl.text.trim().isEmpty ? null : creditorCtrl.text.trim(),
                        totalOwed: owed,
                        installmentAmount: inst,
                        dueDay: due,
                        tenorMonths: tenor,
                      );

                      await _debtService.saveDebt(newDebt);
                      if (mounted) {
                        Navigator.pop(ctx);
                        _loadData();
                      }
                    },
                    child: const Text('Simpan Hutang'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showPayDebtDialog(Debt debt) {
    final amountCtrl = TextEditingController(text: debt.installmentAmount?.toString() ?? '');
    String? selectedAccId = _accounts.isNotEmpty ? _accounts.first.accountId : null;
    final noteCtrl = TextEditingController(text: 'Bayar ${debt.name}');

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.of(ctx).viewInsets.bottom + 20,
            top: 20,
            left: 20,
            right: 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Bayar Hutang: ${debt.name}', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 8),
              Text('Sisa Hutang: ${_currencyFormat.format(debt.remainingOwed)}', style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
              const SizedBox(height: 16),
              TextField(
                controller: amountCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'Nominal Pembayaran (Rp) *', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                value: selectedAccId,
                decoration: const InputDecoration(labelText: 'Sumber Dana (Dompet / Akun) *', border: OutlineInputBorder()),
                items: _accounts.map((a) => DropdownMenuItem(
                  value: a.accountId,
                  child: Text('${a.name} (${_currencyFormat.format(a.balance)})'),
                )).toList(),
                onChanged: (val) {
                  if (val != null) setSheetState(() => selectedAccId = val);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(labelText: 'Catatan (opsional)', border: OutlineInputBorder()),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2E7D32), foregroundColor: Colors.white),
                  onPressed: () async {
                    final amt = int.tryParse(amountCtrl.text.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
                    if (amt <= 0 || selectedAccId == null) {
                      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Nominal dan sumber dana harus dipilih!')));
                      return;
                    }
                    try {
                      await _debtService.payDebt(
                        debtId: debt.id,
                        amount: amt,
                        sourceAccountId: selectedAccId!,
                        date: DateTime.now(),
                        note: noteCtrl.text.trim(),
                      );
                      if (mounted) {
                        Navigator.pop(ctx);
                        _loadData();
                        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Pembayaran hutang berhasil dicatat.')));
                      }
                    } catch (e) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Gagal bayar: $e'), backgroundColor: Colors.red));
                    }
                  },
                  child: const Text('Konfirmasi Pembayaran'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Dashboard Hutang', style: TextStyle(fontWeight: FontWeight.bold)),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 1,
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: 'Tambah Hutang',
            onPressed: _showAddDebtDialog,
          ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _loadData,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Kartu Ringkasan Hutang (Monitoring murni)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E293B),
                        borderRadius: BorderRadius.circular(16),
                        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.08), blurRadius: 10, offset: const Offset(0, 4))],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Row(
                            children: [
                              Icon(Icons.shield_outlined, color: Colors.amber, size: 20),
                              SizedBox(width: 8),
                              Text('Total Kewajiban Hutang', style: TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w500)),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            _currencyFormat.format(_summary?.totalRemaining ?? 0),
                            style: const TextStyle(color: Colors.white, fontSize: 26, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${_summary?.activeDebtCount ?? 0} Hutang Aktif • Pembayaran dipotong hanya saat bayar',
                            style: const TextStyle(color: Colors.white54, fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 24),
                    const Text('Daftar Hutang & Cicilan', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Color(0xFF0F172A))),
                    const SizedBox(height: 12),
                    if (_debts.isEmpty)
                      Container(
                        padding: const EdgeInsets.all(32),
                        alignment: Alignment.center,
                        child: Column(
                          children: [
                            Icon(Icons.check_circle_outline, color: Colors.green.shade400, size: 48),
                            const SizedBox(height: 12),
                            const Text('Tidak ada hutang aktif.', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.black54)),
                            const SizedBox(height: 4),
                            const Text('Keuangan Anda bersih dari kewajiban hutang.', style: TextStyle(fontSize: 12, color: Colors.black38)),
                          ],
                        ),
                      )
                    else
                      ListView.separated(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: _debts.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 12),
                        itemBuilder: (ctx, i) {
                          final d = _debts[i];
                          final isPaid = d.status == 'paid' || d.remainingOwed == 0;
                          return Card(
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            elevation: 1.5,
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(d.name, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                                      Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                        decoration: BoxDecoration(
                                          color: isPaid ? Colors.green.shade50 : Colors.red.shade50,
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: Text(
                                          isPaid ? 'LUNAS' : d.kind.label,
                                          style: TextStyle(
                                            color: isPaid ? Colors.green.shade700 : Colors.red.shade700,
                                            fontSize: 11,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Sisa: ${_currencyFormat.format(d.remainingOwed)} / Total: ${_currencyFormat.format(d.totalOwed)}',
                                    style: const TextStyle(fontSize: 13, color: Colors.black87),
                                  ),
                                  if (d.installmentAmount != null || d.dueDay != null) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      'Cicilan: ${_currencyFormat.format(d.installmentAmount ?? 0)}/bln • Jatuh tempo tgl ${d.dueDay ?? "-"}',
                                      style: const TextStyle(fontSize: 12, color: Colors.black54),
                                    ),
                                  ],
                                  const SizedBox(height: 12),
                                  if (!isPaid)
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: ElevatedButton.icon(
                                        style: ElevatedButton.styleFrom(
                                          backgroundColor: const Color(0xFF2E7D32),
                                          foregroundColor: Colors.white,
                                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                        ),
                                        icon: const Icon(Icons.payment, size: 16),
                                        label: const Text('Bayar Cicilan'),
                                        onPressed: () => _showPayDebtDialog(d),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                  ],
                ),
              ),
            ),
    );
  }
}
