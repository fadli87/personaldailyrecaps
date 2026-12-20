import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../providers/finance_providers.dart';
import '../../services/investment_service.dart';
import '../home_screen.dart' show currency;

String formatInvestmentQty(double qty, String? unit) {
  final s = qty
      .toStringAsFixed(4)
      .replaceAll(RegExp(r'0+$'), '')
      .replaceAll(RegExp(r'\.$'), '')
      .replaceAll('.', ',');
  if (unit != null && unit.trim().isNotEmpty) {
    return '$s $unit';
  }
  return s;
}

void invalidateInvestmentProviders(WidgetRef ref) {
  ref.invalidate(investmentPortfolioProvider);
  ref.invalidate(netWorthSummaryProvider);
  ref.invalidate(accountsProvider);
  ref.invalidate(accountBalancesProvider);
  ref.invalidate(dashboardLedgerProvider);
  ref.invalidate(monthSummaryProvider);
  ref.invalidate(transactionsProvider);
}

class InvestmentDetailScreen extends ConsumerStatefulWidget {
  final String assetId;

  const InvestmentDetailScreen({super.key, required this.assetId});

  @override
  ConsumerState<InvestmentDetailScreen> createState() =>
      _InvestmentDetailScreenState();
}

class _InvestmentDetailScreenState
    extends ConsumerState<InvestmentDetailScreen> {
  final InvestmentService _service = InvestmentService();
  late Future<List<InvestmentHistoryItem>> _historyFuture;

  @override
  void initState() {
    super.initState();
    _historyFuture = _service.getAssetHistory(widget.assetId);
  }

  void _reload() {
    invalidateInvestmentProviders(ref);
    setState(() {
      _historyFuture = _service.getAssetHistory(widget.assetId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final portfolioAsync = ref.watch(investmentPortfolioProvider);
    final isPrivacy = ref.watch(privacyModeProvider);
    String fmt(int v) => isPrivacy ? 'Rp ••••••' : currency.format(v);

    return portfolioAsync.when(
      loading: () => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => Scaffold(
        appBar: AppBar(title: const Text('Detail Aset')),
        body: Center(child: Text('Gagal memuat aset: $e')),
      ),
      data: (portfolio) {
        final item = portfolio.items.cast<InvestmentAssetSummary?>().firstWhere(
              (e) => e?.account.id == widget.assetId,
              orElse: () => null,
            );
        if (item == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Detail Aset')),
            body: const Center(child: Text('Aset tidak ditemukan.')),
          );
        }

        final acc = item.account;
        final isProfit = item.profitLoss >= 0;
        final isUnitBased = InvestmentService.isUnitBasedAsset(acc);
        final lastDateText = item.lastValuationDate != null
            ? DateFormat('d MMM yyyy', 'id_ID').format(item.lastValuationDate!)
            : 'Belum pernah';

        return Scaffold(
          appBar: AppBar(
            title: Text(acc.platform != null && acc.platform!.isNotEmpty
                ? '${acc.name} (${acc.platform})'
                : acc.name),
            actions: [
              IconButton(
                tooltip: isPrivacy ? 'Tampilkan Nominal' : 'Mode Privasi',
                icon: Icon(
                  isPrivacy
                      ? Icons.visibility_off_rounded
                      : Icons.visibility_rounded,
                ),
                onPressed: () =>
                    ref.read(privacyModeProvider.notifier).toggle(),
              ),
            ],
          ),
          body: RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                // Header angka
                Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (acc.subtype != null && acc.subtype!.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            acc.subtype!.toUpperCase(),
                            style: const TextStyle(
                              color: Color(0xFF94A3B8),
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                      Text(
                        fmt(item.marketValue),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _headerRow('Modal', fmt(item.modal)),
                      const SizedBox(height: 4),
                      _headerRow(
                        'Untung / Rugi',
                        isPrivacy
                            ? '•••'
                            : '${isProfit ? '+' : ''}${currency.format(item.profitLoss)} (${item.profitLossPercent.toStringAsFixed(1)}%)',
                        valueColor: isProfit
                            ? const Color(0xFF4ADE80)
                            : const Color(0xFFF87171),
                      ),
                      if (acc.quantity != null) ...[
                        const SizedBox(height: 4),
                        _headerRow(
                          'Jumlah',
                          isPrivacy
                              ? '•••'
                              : formatInvestmentQty(acc.quantity!, acc.unit),
                        ),
                      ],
                      if (item.avgBuyPrice != null) ...[
                        const SizedBox(height: 4),
                        _headerRow(
                          'Harga Beli Rata-rata',
                          isPrivacy
                              ? 'Rp ••••••'
                              : '${currency.format(item.avgBuyPrice!.round())} / ${acc.unit ?? 'unit'}',
                        ),
                      ],
                      const SizedBox(height: 8),
                      Text(
                        'Nilai terakhir diperbarui: $lastDateText',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // 4 tombol aksi (1 tugas per tombol, min 48px)
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 48,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF0F766E),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () =>
                              _showBuySheet(context, item, isUnitBased),
                          icon: const Icon(Icons.add_shopping_cart, size: 18),
                          label: const Text('Beli / Top Up',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: SizedBox(
                        height: 48,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFF0F172A),
                            side: const BorderSide(color: Color(0xFFCBD5E1)),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () =>
                              _showSellSheet(context, item, isUnitBased),
                          icon: const Icon(Icons.payments_outlined, size: 18),
                          label: const Text('Jual / Cairkan',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: SizedBox(
                        height: 48,
                        child: ElevatedButton.icon(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: const Color(0xFF1D4ED8),
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () =>
                              _showUpdatePriceSheet(context, item, isUnitBased),
                          icon: const Icon(Icons.price_change_outlined,
                              size: 18),
                          label: const Text('Perbarui Harga',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: SizedBox(
                        height: 48,
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.red.shade700,
                            side: BorderSide(color: Colors.red.shade200),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          onPressed: () => _showCorrectionSheet(context, item),
                          icon: const Icon(Icons.edit_note, size: 18),
                          label: const Text('Koreksi Data',
                              style: TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 22),
                const Text(
                  'Riwayat',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 8),

                FutureBuilder<List<InvestmentHistoryItem>>(
                  future: _historyFuture,
                  builder: (context, snap) {
                    if (snap.connectionState == ConnectionState.waiting) {
                      return const Padding(
                        padding: EdgeInsets.all(24),
                        child: Center(child: CircularProgressIndicator()),
                      );
                    }
                    final history = snap.data ?? const [];
                    if (history.isEmpty) {
                      return Card(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: const Padding(
                          padding: EdgeInsets.all(20),
                          child: Center(
                            child: Text(
                              'Belum ada riwayat transaksi atau pembaruan harga.',
                              style: TextStyle(color: Colors.black54),
                            ),
                          ),
                        ),
                      );
                    }
                    return Column(
                      children: history.map((h) {
                        final iconData = switch (h.kind) {
                          InvestmentHistoryKind.buy => Icons.arrow_downward,
                          InvestmentHistoryKind.sell => Icons.arrow_upward,
                          InvestmentHistoryKind.valuation =>
                            Icons.trending_up_rounded,
                          InvestmentHistoryKind.income => Icons.add_circle_outline,
                          InvestmentHistoryKind.expense =>
                            Icons.remove_circle_outline,
                          InvestmentHistoryKind.correction => Icons.edit_note,
                        };
                        final color = switch (h.kind) {
                          InvestmentHistoryKind.buy => Colors.teal.shade700,
                          InvestmentHistoryKind.sell => Colors.indigo.shade700,
                          InvestmentHistoryKind.valuation =>
                            Colors.blue.shade700,
                          InvestmentHistoryKind.income => Colors.green.shade700,
                          InvestmentHistoryKind.expense => Colors.red.shade700,
                          InvestmentHistoryKind.correction =>
                            Colors.orange.shade800,
                        };
                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: ListTile(
                            minVerticalPadding: 10,
                            leading: CircleAvatar(
                              backgroundColor: color.withOpacity(0.12),
                              child: Icon(iconData, color: color, size: 18),
                            ),
                            title: Text(
                              h.title,
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700),
                            ),
                            subtitle: Text(
                              '${DateFormat('d MMM yyyy', 'id_ID').format(h.date)} • ${h.subtitle}',
                              style: const TextStyle(fontSize: 12),
                            ),
                            trailing: h.amount != null
                                ? Text(
                                    fmt(h.amount!),
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: color,
                                    ),
                                  )
                                : null,
                            onTap: () => _showHistoryItemDialog(context, h, fmt),
                          ),
                        );
                      }).toList(),
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _headerRow(String label, String value, {Color? valueColor}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label,
            style: const TextStyle(color: Colors.white70, fontSize: 13)),
        Text(
          value,
          style: TextStyle(
            color: valueColor ?? Colors.white,
            fontWeight: FontWeight.bold,
            fontSize: 13,
          ),
        ),
      ],
    );
  }

  Future<void> _showHistoryItemDialog(
    BuildContext context,
    InvestmentHistoryItem item,
    String Function(int) fmt,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(item.title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Tanggal: ${DateFormat('d MMMM yyyy', 'id_ID').format(item.date)}',
            ),
            if (item.amount != null) ...[
              const SizedBox(height: 6),
              Text('Nominal: ${fmt(item.amount!)}'),
            ],
            const SizedBox(height: 6),
            Text('Catatan: ${item.subtitle}'),
          ],
        ),
        actions: [
          if (item.canSoftDelete)
            TextButton(
              style: TextButton.styleFrom(foregroundColor: Colors.red),
              onPressed: () async {
                final confirm = await showDialog<bool>(
                  context: ctx,
                  builder: (c2) => AlertDialog(
                    title: const Text('Hapus Riwayat?'),
                    content: const Text(
                      'Item ini akan dihapus lembut (soft delete) dari riwayat.',
                    ),
                    actions: [
                      TextButton(
                        onPressed: () => Navigator.pop(c2, false),
                        child: const Text('Batal'),
                      ),
                      ElevatedButton(
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.red,
                          foregroundColor: Colors.white,
                        ),
                        onPressed: () => Navigator.pop(c2, true),
                        child: const Text('Hapus'),
                      ),
                    ],
                  ),
                );
                if (confirm == true) {
                  await _service.softDeleteHistoryItem(item);
                  if (ctx.mounted) Navigator.pop(ctx);
                  _reload();
                }
              },
              child: const Text('Hapus'),
            ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Tutup'),
          ),
        ],
      ),
    );
  }

  Future<void> _showBuySheet(
    BuildContext context,
    InvestmentAssetSummary item,
    bool isUnitBased,
  ) async {
    final accounts = await ref.read(accountsProvider.future);
    final balances = await ref.read(accountBalancesProvider.future);
    final balMap = {for (final b in balances) b.accountId: b.balance};
    final wallets = accounts
        .where((a) => a.isActive && !a.isAssetOrInvestment)
        .toList();

    if (wallets.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Belum ada dompet sumber aktif.')),
        );
      }
      return;
    }

    String walletId = wallets.first.id;
    final amountCtrl = TextEditingController();
    final qtyCtrl = TextEditingController();
    DateTime pickedDate = DateTime.now();

    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final selectedWallet =
              wallets.firstWhere((w) => w.id == walletId);
          final beforeBal =
              balMap[selectedWallet.id] ?? selectedWallet.openingBalance;
          final payAmount = int.tryParse(amountCtrl.text.trim()) ?? 0;
          final afterBal = beforeBal - payAmount;

          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              20,
              20,
              MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Beli / Top Up ${item.account.name}',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    value: walletId,
                    decoration: const InputDecoration(
                      labelText: 'Dompet Sumber',
                      border: OutlineInputBorder(),
                    ),
                    items: wallets
                        .map((w) => DropdownMenuItem(
                              value: w.id,
                              child: Text(
                                '${w.name} (${currency.format(balMap[w.id] ?? w.openingBalance)})',
                              ),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setModalState(() => walletId = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: amountCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Nominal Bayar (Rp)',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setModalState(() {}),
                  ),
                  if (isUnitBased) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: qtyCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText:
                            'Jumlah Unit Didapat (${item.account.unit ?? 'unit'})',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Tanggal'),
                    subtitle: Text(
                      DateFormat('d MMM yyyy', 'id_ID').format(pickedDate),
                    ),
                    trailing: const Icon(Icons.calendar_today, size: 18),
                    onTap: () async {
                      final d = await showDatePicker(
                        context: ctx,
                        initialDate: pickedDate,
                        firstDate: DateTime(2015),
                        lastDate: DateTime.now(),
                      );
                      if (d != null) setModalState(() => pickedDate = d);
                    },
                  ),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Pratinjau: Saldo ${selectedWallet.name} ${currency.format(beforeBal)} menjadi ${currency.format(afterBal)}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 48,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0F766E),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () async {
                        final amount = int.tryParse(amountCtrl.text.trim()) ?? 0;
                        if (amount <= 0) return;
                        final addQty = isUnitBased
                            ? double.tryParse(
                                qtyCtrl.text.trim().replaceAll(',', '.'))
                            : null;
                        if (isUnitBased && (addQty == null || addQty <= 0)) {
                          ScaffoldMessenger.of(ctx).showSnackBar(
                            const SnackBar(
                              content:
                                  Text('Masukkan jumlah unit yang didapat.'),
                            ),
                          );
                          return;
                        }
                        await _service.buyInvestment(
                          fromWalletId: walletId,
                          assetId: item.account.id,
                          amount: amount,
                          tanggal: pickedDate,
                          addQuantity: addQty,
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                        _reload();
                      },
                      child: const Text('Simpan Pembelian'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showSellSheet(
    BuildContext context,
    InvestmentAssetSummary item,
    bool isUnitBased,
  ) async {
    final accounts = await ref.read(accountsProvider.future);
    final balances = await ref.read(accountBalancesProvider.future);
    final balMap = {for (final b in balances) b.accountId: b.balance};
    final wallets = accounts
        .where((a) => a.isActive && !a.isAssetOrInvestment)
        .toList();

    if (wallets.isEmpty) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Belum ada dompet tujuan aktif.')),
        );
      }
      return;
    }

    String walletId = wallets.first.id;
    final amountCtrl = TextEditingController();
    final qtyCtrl = TextEditingController();
    DateTime pickedDate = DateTime.now();

    if (!context.mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final selectedWallet =
              wallets.firstWhere((w) => w.id == walletId);
          final beforeBal =
              balMap[selectedWallet.id] ?? selectedWallet.openingBalance;
          final sellAmount = int.tryParse(amountCtrl.text.trim()) ?? 0;
          final preview = _service.previewSell(
            modalBefore: item.modal,
            marketValueBefore: item.marketValue,
            sellAmount: sellAmount,
          );
          final afterBal = beforeBal + sellAmount;

          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              20,
              20,
              MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Jual / Cairkan ${item.account.name}',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    value: walletId,
                    decoration: const InputDecoration(
                      labelText: 'Dompet Tujuan',
                      border: OutlineInputBorder(),
                    ),
                    items: wallets
                        .map((w) => DropdownMenuItem(
                              value: w.id,
                              child: Text(w.name),
                            ))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setModalState(() => walletId = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: amountCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Nominal Diterima (Rp)',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => setModalState(() {}),
                  ),
                  if (isUnitBased) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: qtyCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText:
                            'Jumlah Unit Dijual (${item.account.unit ?? 'unit'})',
                        border: const OutlineInputBorder(),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Tanggal'),
                    subtitle: Text(
                      DateFormat('d MMM yyyy', 'id_ID').format(pickedDate),
                    ),
                    trailing: const Icon(Icons.calendar_today, size: 18),
                    onTap: () async {
                      final d = await showDatePicker(
                        context: ctx,
                        initialDate: pickedDate,
                        firstDate: DateTime(2015),
                        lastDate: DateTime.now(),
                      );
                      if (d != null) setModalState(() => pickedDate = d);
                    },
                  ),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF1F5F9),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      'Pratinjau: Modal berkurang ${currency.format(preview.modalReduced)} • ${preview.gainOrLoss >= 0 ? 'Hasil investasi' : 'Rugi terealisasi'}: ${currency.format(preview.gainOrLoss.abs())}\nSaldo ${selectedWallet.name} ${currency.format(beforeBal)} menjadi ${currency.format(afterBal)}',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    height: 48,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0F172A),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () async {
                        final amount = int.tryParse(amountCtrl.text.trim()) ?? 0;
                        if (amount <= 0) return;
                        final sellQty = isUnitBased
                            ? double.tryParse(
                                qtyCtrl.text.trim().replaceAll(',', '.'))
                            : null;
                        await _service.sellInvestment(
                          assetId: item.account.id,
                          toWalletId: walletId,
                          sellAmount: amount,
                          tanggal: pickedDate,
                          sellQuantity: sellQty,
                        );
                        if (ctx.mounted) Navigator.pop(ctx);
                        _reload();
                      },
                      child: const Text('Simpan Penjualan'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showUpdatePriceSheet(
    BuildContext context,
    InvestmentAssetSummary item,
    bool isUnitBased,
  ) async {
    final inputCtrl = TextEditingController();
    final qty = item.account.quantity ?? 0.0;
    final today = DateTime.now();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final parsed = int.tryParse(inputCtrl.text.trim()) ?? 0;
          final computedTotal =
              isUnitBased ? (parsed * qty).round() : parsed;

          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              20,
              20,
              MediaQuery.of(ctx).viewInsets.bottom + 24,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Perbarui Harga ${item.account.name}',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Tanggal: ${DateFormat('d MMM yyyy', 'id_ID').format(today)} (hari ini)',
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
                const SizedBox(height: 14),
                TextField(
                  controller: inputCtrl,
                  autofocus: true,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(
                    labelText: isUnitBased
                        ? 'Harga per ${item.account.unit ?? 'unit'} (Rp)'
                        : 'Nilai Total Pasar (Rp)',
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (_) => setModalState(() {}),
                ),
                if (isUnitBased) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Nilai pasar otomatis: ${currency.format(computedTotal)} (${formatInvestmentQty(qty, item.account.unit)})',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF1D4ED8),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  height: 48,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF1D4ED8),
                      foregroundColor: Colors.white,
                    ),
                    onPressed: () async {
                      final raw = int.tryParse(inputCtrl.text.trim()) ?? 0;
                      if (raw <= 0) return;
                      final newTotal =
                          isUnitBased ? (raw * qty).round() : raw;
                      final anomaly = InvestmentService.checkValuationAnomaly(
                        modal: item.modal,
                        newMarketValue: newTotal,
                      );
                      if (anomaly.needsConfirmation) {
                        final confirm = await showDialog<bool>(
                          context: ctx,
                          builder: (c2) => AlertDialog(
                            title: const Text('Nilai Terlalu Jauh dari Modal'),
                            content: Text(
                              'Nilai baru (${currency.format(newTotal)}) berbeda ${anomaly.ratio.toStringAsFixed(1)}x dari modal (${currency.format(item.modal)}). Tetap simpan?',
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(c2, false),
                                child: const Text('Periksa Ulang'),
                              ),
                              ElevatedButton(
                                onPressed: () => Navigator.pop(c2, true),
                                child: const Text('Ya, Simpan'),
                              ),
                            ],
                          ),
                        );
                        if (confirm != true) return;
                      }

                      await _service.upsertValuation(
                        accountId: item.account.id,
                        date: today,
                        value: newTotal,
                        quantity: isUnitBased ? qty : null,
                        unitPrice: isUnitBased ? raw : null,
                      );
                      if (ctx.mounted) Navigator.pop(ctx);
                      _reload();
                    },
                    child: const Text('Simpan Harga'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _showCorrectionSheet(
    BuildContext context,
    InvestmentAssetSummary item,
  ) async {
    final acc = item.account;
    final nameCtrl = TextEditingController(text: acc.name);
    final subtypeCtrl = TextEditingController(text: acc.subtype ?? '');
    final platformCtrl = TextEditingController(text: acc.platform ?? '');
    final qtyCtrl = TextEditingController(
      text: acc.quantity != null ? acc.quantity.toString() : '',
    );
    final modalCtrl =
        TextEditingController(text: acc.openingBalance.toString());
    final reasonCtrl = TextEditingController();

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          MediaQuery.of(ctx).viewInsets.bottom + 24,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Koreksi Data Aset',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.red.shade50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.red.shade300),
                ),
                child: Text(
                  'Koreksi tidak mengubah saldo dompet. Untuk pembelian/penjualan gunakan Beli/Jual.',
                  style: TextStyle(
                    color: Colors.red.shade800,
                    fontWeight: FontWeight.w600,
                    fontSize: 12,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nama Aset',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: subtypeCtrl,
                decoration: const InputDecoration(
                  labelText: 'Jenis Aset',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: platformCtrl,
                decoration: const InputDecoration(
                  labelText: 'Platform',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: qtyCtrl,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'Jumlah (${acc.unit ?? 'unit'})',
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: modalCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Modal Awal (Rp)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: reasonCtrl,
                decoration: const InputDecoration(
                  labelText: 'Catatan / Alasan Koreksi',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 48,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.red.shade700,
                    foregroundColor: Colors.white,
                  ),
                  onPressed: () async {
                    try {
                      final parsedQty = qtyCtrl.text.trim().isEmpty
                          ? null
                          : double.tryParse(
                              qtyCtrl.text.trim().replaceAll(',', '.'));
                      final parsedModal =
                          int.tryParse(modalCtrl.text.trim()) ??
                              acc.openingBalance;
                      await _service.correctAssetData(
                        assetId: acc.id,
                        name: nameCtrl.text,
                        subtype: subtypeCtrl.text,
                        platform: platformCtrl.text,
                        quantity: parsedQty,
                        openingBalance: parsedModal,
                        reason: reasonCtrl.text,
                      );
                      if (ctx.mounted) Navigator.pop(ctx);
                      _reload();
                    } catch (e) {
                      if (ctx.mounted) {
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          SnackBar(content: Text(e.toString())),
                        );
                      }
                    }
                  },
                  child: const Text('Simpan Koreksi'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
