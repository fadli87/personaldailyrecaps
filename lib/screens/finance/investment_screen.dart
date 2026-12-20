import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../models/account.dart';
import '../../models/asset_valuation.dart';
import '../../providers/finance_providers.dart';
import '../../services/investment_service.dart';
import '../home_screen.dart' show currency;

class InvestmentScreen extends ConsumerWidget {
  const InvestmentScreen({super.key});

  void _invalidateAll(WidgetRef ref) {
    ref.invalidate(investmentPortfolioProvider);
    ref.invalidate(netWorthSummaryProvider);
    ref.invalidate(accountsProvider);
    ref.invalidate(accountBalancesProvider);
    ref.invalidate(dashboardLedgerProvider);
    ref.invalidate(monthSummaryProvider);
    ref.invalidate(transactionsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final portfolioAsync = ref.watch(investmentPortfolioProvider);
    final isPrivacy = ref.watch(privacyModeProvider);
    String fmt(int v) => isPrivacy ? 'Rp ••••••' : currency.format(v);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Aset & Investasi'),
        actions: [
          IconButton(
            tooltip: isPrivacy ? 'Tampilkan Nominal' : 'Mode Privasi',
            icon: Icon(
              isPrivacy ? Icons.visibility_off_rounded : Icons.visibility_rounded,
            ),
            onPressed: () => ref.read(privacyModeProvider.notifier).toggle(),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showAddAssetDialog(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('Tambah Produk'),
      ),
      body: portfolioAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Gagal memuat aset: $e')),
        data: (portfolio) {
          final isProfit = portfolio.totalProfitLoss >= 0;
          return RefreshIndicator(
            onRefresh: () async => _invalidateAll(ref),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 90),
              children: [
                Container(
                  padding: const EdgeInsets.all(20),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF0F172A), Color(0xFF1E293B)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'PORTOFOLIO INVESTASI & ASET',
                        style: TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        fmt(portfolio.totalMarketValue),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Total Modal: ${fmt(portfolio.totalModal)}',
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 12),
                          ),
                          Text(
                            isPrivacy
                                ? 'Untung/Rugi: •••'
                                : '${isProfit ? '+' : ''}${currency.format(portfolio.totalProfitLoss)} (${portfolio.totalProfitLossPercent.toStringAsFixed(1)}%)',
                            style: TextStyle(
                              color: isProfit
                                  ? const Color(0xFF4ADE80)
                                  : const Color(0xFFF87171),
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),
                if (portfolio.items.isEmpty)
                  Card(
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                    child: const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(
                        child: Text(
                          'Belum ada produk investasi/aset.\nTekan "Tambah Produk" untuk menambahkan (Emas, Reksadana, Saham, Crypto, dll.).',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Colors.grey),
                        ),
                      ),
                    ),
                  )
                else
                  ...portfolio.items.map((item) => _buildAssetCard(
                        context,
                        ref,
                        item,
                        isPrivacy,
                        fmt,
                      )),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildAssetCard(
    BuildContext context,
    WidgetRef ref,
    InvestmentAssetSummary item,
    bool isPrivacy,
    String Function(int) fmt,
  ) {
    final acc = item.account;
    final isProfit = item.profitLoss >= 0;
    final metaParts = <String>[
      if (acc.subtype != null && acc.subtype!.isNotEmpty) acc.subtype!,
      if (acc.platform != null && acc.platform!.isNotEmpty) acc.platform!,
      if (acc.quantity != null && acc.quantity! > 0)
        '${acc.quantity!.toStringAsFixed(acc.quantity! == acc.quantity!.roundToDouble() ? 0 : 4)} ${acc.unit ?? 'unit'}',
    ];
    final avgBuy = item.avgBuyPrice;

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              acc.name,
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.bold),
                            ),
                          ),
                          if (item.isInProcess) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.amber.shade100,
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                'Dalam proses',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: Colors.amber.shade900,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      if (metaParts.isNotEmpty)
                        Text(
                          metaParts.join(' • '),
                          style: TextStyle(
                              fontSize: 12, color: Colors.grey.shade600),
                        ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      fmt(item.marketValue),
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    Text(
                      isPrivacy
                          ? '•••'
                          : '${isProfit ? '+' : ''}${currency.format(item.profitLoss)} (${item.profitLossPercent.toStringAsFixed(1)}%)',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: isProfit
                            ? Colors.green.shade700
                            : Colors.red.shade700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Modal disetor: ${fmt(item.modal)}',
              style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
            ),
            Text(
              item.lastValuationDate != null
                  ? 'Nilai terakhir diperbarui: ${DateFormat('d MMM yyyy', 'id_ID').format(item.lastValuationDate!)}'
                  : 'Nilai terakhir diperbarui: Belum pernah',
              style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
            ),
            if (avgBuy != null)
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Text(
                  'Rata-rata beli: ${isPrivacy ? 'Rp ••••••' : currency.format(avgBuy.round())}/${acc.unit ?? 'unit'}',
                  style: TextStyle(
                      fontSize: 11,
                      color: Colors.teal.shade700,
                      fontWeight: FontWeight.w500),
                ),
              ),
            const Divider(height: 20),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                OutlinedButton.icon(
                  icon: const Icon(Icons.add_circle_outline, size: 16),
                  label: const Text('Beli / Top Up', style: TextStyle(fontSize: 12)),
                  onPressed: () => _showBuyDialog(context, ref, acc),
                ),
                OutlinedButton.icon(
                  icon: const Icon(Icons.sell_outlined, size: 16),
                  label: const Text('Jual / Tarik', style: TextStyle(fontSize: 12)),
                  onPressed: () => _showSellDialog(context, ref, item),
                ),
                ElevatedButton.icon(
                  icon: const Icon(Icons.trending_up, size: 16),
                  label: Text(
                    InvestmentService.isUnitBasedAsset(acc)
                        ? 'Perbarui Harga'
                        : 'Perbarui Nilai',
                    style: const TextStyle(fontSize: 12),
                  ),
                  onPressed: () => _showUpdateValuationDialog(context, ref, item),
                ),
                TextButton(
                  onPressed: () => _showFeeOrDividendDialog(context, ref, acc),
                  child: const Text('Biaya / Dividen', style: TextStyle(fontSize: 12)),
                ),
                TextButton(
                  onPressed: () => _showValuationHistoryDialog(context, ref, acc),
                  child: const Text('Riwayat Nilai', style: TextStyle(fontSize: 12)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showAddAssetDialog(BuildContext context, WidgetRef ref) async {
    final nameCtrl = TextEditingController();
    final subtypeCtrl = TextEditingController(text: 'Emas');
    final platformCtrl = TextEditingController();
    final qtyCtrl = TextEditingController();
    final unitCtrl = TextEditingController();
    final modalCtrl = TextEditingController(text: '0');
    final marketCtrl = TextEditingController(text: '0');

    final presets = <String>[
      'Emas',
      'Reksadana',
      'Saham',
      'Crypto',
      'Obligasi/SBN',
      'Deposito',
      'P2P Lending',
      'Properti',
      'Usaha/Bisnis',
      'Lainnya',
    ];

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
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
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Text(
                  'Tambah Produk Investasi / Aset',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nama Produk (misal: Emas Antam, Bibit RDPU)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: presets
                      .map((p) => ActionChip(
                            label: Text(p, style: const TextStyle(fontSize: 11)),
                            onPressed: () =>
                                setSheetState(() => subtypeCtrl.text = p),
                          ))
                      .toList(),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: subtypeCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Jenis Investasi (bebas ketik)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: platformCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Platform (opsional, misal: Bibit, Ajaib, Pegadaian)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.amber.shade300),
                  ),
                  child: const Text(
                    'Saldo awal hanya untuk aset yang sudah dimiliki sebelum memakai aplikasi (tidak mengurangi saldo dompet). Untuk pembelian baru, biarkan modal 0 lalu gunakan Beli / Top Up.',
                    style: TextStyle(fontSize: 11, color: Color(0xFF78350F)),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: qtyCtrl,
                        keyboardType:
                            const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Jumlah/Unit (opsional)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: unitCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Satuan (gram/lembar/koin)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.amber.shade300),
                  ),
                  child: const Text(
                    'Saldo awal hanya untuk aset yang sudah dimiliki sebelum memakai aplikasi (tidak mengurangi saldo dompet). Untuk pembelian baru, biarkan modal 0 lalu gunakan Beli / Top Up.',
                    style: TextStyle(fontSize: 11, color: Color(0xFF78350F)),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: modalCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Modal Awal (Rp)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: marketCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(
                          labelText: 'Nilai Pasar Awal (Rp)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () async {
                    final name = nameCtrl.text.trim();
                    if (name.isEmpty) return;
                    final modal = int.tryParse(modalCtrl.text.trim()) ?? 0;
                    final market = int.tryParse(marketCtrl.text.trim()) ?? modal;
                    final qty = double.tryParse(qtyCtrl.text.trim());
                    final unit = unitCtrl.text.trim().isEmpty
                        ? null
                        : unitCtrl.text.trim();
                    if (qty != null && qty > 0 && unit == null) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                              'Satuan (gram/lembar/koin) wajib diisi jika jumlah diisi.'),
                          backgroundColor: Colors.red,
                        ),
                      );
                      return;
                    }
                    final subtypeText = subtypeCtrl.text.trim().isEmpty
                        ? null
                        : subtypeCtrl.text.trim();
                    if (!InvestmentService.isSubtypeUnitConsistent(
                      subtype: subtypeText,
                      unit: unit,
                    )) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text(
                              'Satuan "gram" hanya boleh untuk jenis Emas atau Logam. Silakan pilih ulang jenis aset.'),
                          backgroundColor: Colors.red,
                        ),
                      );
                      return;
                    }

                    final acc = Account.create(
                      name: name,
                      kind: 'investasi',
                      subtype: subtypeText,
                      platform: platformCtrl.text.trim().isEmpty
                          ? null
                          : platformCtrl.text.trim(),
                      quantity: qty,
                      unit: unit,
                      openingBalance: modal,
                      openingDate: DateTime.now(),
                    );
                    await ref.read(ledgerServiceProvider).saveAccount(acc);
                    if (market > 0 || modal > 0) {
                      await ref.read(investmentServiceProvider).upsertValuation(
                            accountId: acc.id,
                            date: DateTime.now(),
                            value: market > 0 ? market : modal,
                            quantity: qty,
                          );
                    }
                    _invalidateAll(ref);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: const Text('Simpan Produk'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showBuyDialog(
    BuildContext context,
    WidgetRef ref,
    Account asset,
  ) async {
    final allAccounts = await ref.read(ledgerServiceProvider).getAccounts();
    final wallets = allAccounts.where((a) => !a.isAssetOrInvestment).toList();
    if (wallets.isEmpty || !context.mounted) return;

    String selectedWalletId = wallets.first.id;
    final amountCtrl = TextEditingController();
    final addQtyCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    final hasUnit = asset.unit != null && asset.unit!.isNotEmpty;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text('Beli / Top Up ${asset.name}'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedWalletId,
                  decoration: const InputDecoration(
                    labelText: 'Dari Dompet',
                    border: OutlineInputBorder(),
                  ),
                  items: wallets
                      .map((w) =>
                          DropdownMenuItem(value: w.id, child: Text(w.name)))
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDlgState(() => selectedWalletId = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amountCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Nominal Keluar Riil (Rp)',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (hasUnit) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: addQtyCtrl,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Tambah jumlah (${asset.unit}) (opsional)',
                      hintText: 'Contoh: 0.0044',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Catatan (mis. voucher/diskon, opsional)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: () async {
                final amt = int.tryParse(amountCtrl.text.trim()) ?? 0;
                if (amt <= 0) return;
                final addQty = double.tryParse(
                    addQtyCtrl.text.trim().replaceAll(',', '.'));
                await ref.read(investmentServiceProvider).buyInvestment(
                      fromWalletId: selectedWalletId,
                      assetId: asset.id,
                      amount: amt,
                      tanggal: DateTime.now(),
                      addQuantity: addQty,
                      note: noteCtrl.text.trim().isEmpty
                          ? null
                          : noteCtrl.text.trim(),
                    );
                _invalidateAll(ref);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Simpan Transfer'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showSellDialog(
    BuildContext context,
    WidgetRef ref,
    InvestmentAssetSummary item,
  ) async {
    final allAccounts = await ref.read(ledgerServiceProvider).getAccounts();
    final wallets = allAccounts.where((a) => !a.isAssetOrInvestment).toList();
    if (wallets.isEmpty || !context.mounted) return;

    String selectedWalletId = wallets.first.id;
    final amountCtrl = TextEditingController();
    final noteCtrl = TextEditingController();
    final invService = ref.read(investmentServiceProvider);

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final sellAmt = int.tryParse(amountCtrl.text.trim()) ?? 0;
          final preview = invService.previewSell(
            modalBefore: item.modal,
            marketValueBefore: item.marketValue,
            sellAmount: sellAmt,
          );
          return AlertDialog(
            title: Text('Jual / Tarik ${item.account.name}'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: selectedWalletId,
                    decoration: const InputDecoration(
                      labelText: 'Masuk ke Dompet',
                      border: OutlineInputBorder(),
                    ),
                    items: wallets
                        .map((w) =>
                            DropdownMenuItem(value: w.id, child: Text(w.name)))
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setDlgState(() => selectedWalletId = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: amountCtrl,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setDlgState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Nominal Diterima (Rp)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (sellAmt > 0) ...[
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.blueGrey.shade50,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Rincian Konfirmasi:',
                            style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                                color: Colors.blueGrey.shade800),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '• Modal berkurang: ${currency.format(preview.modalReduced)}',
                            style: const TextStyle(fontSize: 12),
                          ),
                          Text(
                            preview.gainOrLoss >= 0
                                ? '• Hasil investasi (untung): +${currency.format(preview.gainOrLoss)}'
                                : '• Rugi terealisasi: ${currency.format(preview.gainOrLoss)}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: preview.gainOrLoss >= 0
                                  ? Colors.green.shade700
                                  : Colors.red.shade700,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                  TextField(
                    controller: noteCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Catatan (opsional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Batal'),
              ),
              ElevatedButton(
                onPressed: sellAmt <= 0
                    ? null
                    : () async {
                        await invService.sellInvestment(
                          assetId: item.account.id,
                          toWalletId: selectedWalletId,
                          sellAmount: sellAmt,
                          tanggal: DateTime.now(),
                          note: noteCtrl.text.trim().isEmpty
                              ? null
                              : noteCtrl.text.trim(),
                        );
                        _invalidateAll(ref);
                        if (ctx.mounted) Navigator.pop(ctx);
                      },
                child: const Text('Konfirmasi & Simpan'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showUpdateValuationDialog(
    BuildContext context,
    WidgetRef ref,
    InvestmentAssetSummary item,
  ) async {
    final isUnitBased = InvestmentService.isUnitBasedAsset(item.account);
    final valueCtrl = TextEditingController(text: item.marketValue.toString());
    final qtyCtrl = TextEditingController(
        text: item.account.quantity?.toString() ?? '');
    final unitPriceCtrl = TextEditingController();
    final noteCtrl = TextEditingController();

    void recalcFromUnitPrice() {
      final q = double.tryParse(qtyCtrl.text.trim().replaceAll(',', '.'));
      final up = int.tryParse(unitPriceCtrl.text.trim());
      if (q != null && up != null && up >= 0) {
        valueCtrl.text = (q * up).round().toString();
      }
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) {
          final computedTotal = int.tryParse(valueCtrl.text.trim()) ?? 0;
          return AlertDialog(
            title: Text(
              isUnitBased
                  ? 'Perbarui Harga ${item.account.name}'
                  : 'Perbarui Nilai ${item.account.name}',
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (isUnitBased) ...[
                    Text(
                      'Jumlah tersimpan: ${item.account.quantity ?? 0} ${item.account.unit ?? 'unit'}',
                      style: TextStyle(
                          fontSize: 12,
                          color: Colors.grey.shade700,
                          fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: unitPriceCtrl,
                      keyboardType: TextInputType.number,
                      autofocus: true,
                      decoration: InputDecoration(
                        labelText:
                            'Harga per ${item.account.unit ?? 'unit'} (Rp)',
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (_) => setDlgState(recalcFromUnitPrice),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: Colors.teal.shade50,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Pratinjau Nilai Pasar (otomatis): ${currency.format(computedTotal)}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Colors.teal.shade900,
                        ),
                      ),
                    ),
                  ] else ...[
                    TextField(
                      controller: valueCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Nilai Pasar Total (Rp)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                  const SizedBox(height: 10),
                  TextField(
                    controller: noteCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Catatan (opsional)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Batal'),
              ),
              ElevatedButton(
                onPressed: () async {
                  if (isUnitBased &&
                      (int.tryParse(unitPriceCtrl.text.trim()) == null ||
                          int.parse(unitPriceCtrl.text.trim()) <= 0)) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Masukkan harga per unit yang valid.'),
                        backgroundColor: Colors.red,
                      ),
                    );
                    return;
                  }
                  final val = int.tryParse(valueCtrl.text.trim());
                  if (val == null || val < 0) return;

                  // Poin X.2: Konfirmasi nilai tidak wajar (> 10x atau < 0.1x modal)
                  final anomaly = InvestmentService.checkValuationAnomaly(
                    modal: item.modal,
                    newMarketValue: val,
                  );
                  if (anomaly.needsConfirmation) {
                    final confirmExtreme = await showDialog<bool>(
                      context: ctx,
                      builder: (cCtx) => AlertDialog(
                        title: const Text('Konfirmasi Nilai Tidak Wajar'),
                        content: Text(
                          'Nilai pasar ${currency.format(val)} adalah '
                          '${anomaly.ratio.toStringAsFixed(1)}x dari modal (${currency.format(item.modal)}). Yakin ingin menyimpan?',
                        ),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(cCtx, false),
                            child: const Text('Periksa Ulang'),
                          ),
                          ElevatedButton(
                            onPressed: () => Navigator.pop(cCtx, true),
                            style: ElevatedButton.styleFrom(
                                backgroundColor: Colors.orange.shade800),
                            child: const Text('Ya, Yakin Simpan',
                                style: TextStyle(color: Colors.white)),
                          ),
                        ],
                      ),
                    );
                    if (confirmExtreme != true) return;
                  }

                  final qty =
                      double.tryParse(qtyCtrl.text.trim().replaceAll(',', '.'));
                  final up = int.tryParse(unitPriceCtrl.text.trim());
                  await ref.read(investmentServiceProvider).upsertValuation(
                        accountId: item.account.id,
                        date: DateTime.now(),
                        value: val,
                        quantity: qty,
                        unitPrice: up,
                        note: noteCtrl.text.trim().isEmpty
                            ? null
                            : noteCtrl.text.trim(),
                      );
                  _invalidateAll(ref);
                  if (ctx.mounted) Navigator.pop(ctx);
                },
                child: const Text('Simpan Nilai'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showFeeOrDividendDialog(
    BuildContext context,
    WidgetRef ref,
    Account asset,
  ) async {
    final allAccounts = await ref.read(ledgerServiceProvider).getAccounts();
    final wallets = allAccounts.where((a) => !a.isAssetOrInvestment).toList();
    if (wallets.isEmpty || !context.mounted) return;

    bool isIncome = true;
    String selectedAccountId = wallets.first.id;
    final amountCtrl = TextEditingController();
    final noteCtrl = TextEditingController();

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: Text('Dividen / Biaya (${asset.name})'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: true, label: Text('Hasil Investasi')),
                  ButtonSegment(value: false, label: Text('Biaya Investasi')),
                ],
                selected: {isIncome},
                onSelectionChanged: (s) =>
                    setDlgState(() => isIncome = s.first),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: selectedAccountId,
                decoration: const InputDecoration(
                  labelText: 'Dompet Terkait',
                  border: OutlineInputBorder(),
                ),
                items: wallets
                    .map((w) => DropdownMenuItem(value: w.id, child: Text(w.name)))
                    .toList(),
                onChanged: (v) {
                  if (v != null) setDlgState(() => selectedAccountId = v);
                },
              ),
              const SizedBox(height: 10),
              TextField(
                controller: amountCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Nominal (Rp)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: noteCtrl,
                decoration: const InputDecoration(
                  labelText: 'Catatan (opsional)',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: () async {
                final amt = int.tryParse(amountCtrl.text.trim()) ?? 0;
                if (amt <= 0) return;
                await ref.read(investmentServiceProvider).recordFeeOrDividend(
                      accountId: selectedAccountId,
                      isIncome: isIncome,
                      amount: amt,
                      tanggal: DateTime.now(),
                      note: noteCtrl.text.trim().isEmpty
                          ? '${isIncome ? 'Hasil' : 'Biaya'} ${asset.name}'
                          : noteCtrl.text.trim(),
                    );
                _invalidateAll(ref);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showValuationHistoryDialog(
    BuildContext context,
    WidgetRef ref,
    Account asset,
  ) async {
    final list =
        await ref.read(investmentServiceProvider).getValuations(asset.id);
    if (!context.mounted) return;
    final isPrivacy = ref.read(privacyModeProvider);

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Riwayat Nilai ${asset.name}'),
        content: SizedBox(
          width: double.maxFinite,
          child: list.isEmpty
              ? const Text('Belum ada riwayat valuasi.')
              : ListView.separated(
                  shrinkWrap: true,
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const Divider(height: 12),
                  itemBuilder: (_, i) {
                    final AssetValuation v = list[i];
                    return Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(DateFormat('d MMM yyyy', 'id_ID').format(v.date)),
                        Text(
                          isPrivacy ? 'Rp ••••••' : currency.format(v.value),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ],
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Tutup'),
          ),
        ],
      ),
    );
  }
}
