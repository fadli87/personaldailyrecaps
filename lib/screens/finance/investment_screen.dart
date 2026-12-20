import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../providers/finance_providers.dart';
import '../../services/investment_service.dart';
import '../home_screen.dart' show currency;
import 'investment_detail_screen.dart';
import 'investment_new_asset_wizard.dart';

class InvestmentScreen extends ConsumerWidget {
  const InvestmentScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final portfolioAsync = ref.watch(investmentPortfolioProvider);
    final isPrivacy = ref.watch(privacyModeProvider);
    String fmt(int v) => isPrivacy ? 'Rp ••••••' : currency.format(v);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Investasi'),
        actions: [
          IconButton(
            tooltip: isPrivacy ? 'Tampilkan Nominal' : 'Mode Privasi',
            icon: Icon(
              isPrivacy
                  ? Icons.visibility_off_rounded
                  : Icons.visibility_rounded,
            ),
            onPressed: () => ref.read(privacyModeProvider.notifier).toggle(),
          ),
        ],
      ),
      body: portfolioAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Gagal memuat investasi: $e')),
        data: (portfolio) {
          final isProfit = portfolio.totalProfitLoss >= 0;
          return Column(
            children: [
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () async => invalidateInvestmentProviders(ref),
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
                    children: [
                      // 3 angka total: Modal, Nilai Pasar, Untung/Rugi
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
                            const Text(
                              'RINGKASAN INVESTASI',
                              style: TextStyle(
                                color: Color(0xFF94A3B8),
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.8,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: _summaryMetric(
                                    'Modal',
                                    fmt(portfolio.totalModal),
                                    Colors.white,
                                  ),
                                ),
                                Expanded(
                                  child: _summaryMetric(
                                    'Nilai Pasar',
                                    fmt(portfolio.totalMarketValue),
                                    Colors.white,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Untung / Rugi',
                              style: TextStyle(
                                color: Colors.white.withOpacity(0.7),
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              isPrivacy
                                  ? 'Rp ••••••'
                                  : '${isProfit ? '+' : ''}${currency.format(portfolio.totalProfitLoss)} (${portfolio.totalProfitLossPercent.toStringAsFixed(1)}%)',
                              style: TextStyle(
                                color: isProfit
                                    ? const Color(0xFF4ADE80)
                                    : const Color(0xFFF87171),
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      if (portfolio.items.isEmpty)
                        Card(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: const Padding(
                            padding: EdgeInsets.all(24),
                            child: Column(
                              children: [
                                Icon(Icons.savings_outlined,
                                    size: 40, color: Colors.grey),
                                SizedBox(height: 10),
                                Text(
                                  'Belum ada aset investasi',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                SizedBox(height: 4),
                                Text(
                                  'Ketuk "+ Aset Baru" di bawah untuk mencatat emas, reksadana, saham, atau aset lainnya.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                      color: Colors.black54, fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                        )
                      else
                        ...portfolio.items.map(
                          (item) => _AssetCard(
                            item: item,
                            isPrivacy: isPrivacy,
                            fmt: fmt,
                            onTap: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => InvestmentDetailScreen(
                                  assetId: item.account.id,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),

              // Tombol besar di bawah: + Aset Baru (min 48px)
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                  child: SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF0F766E),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const InvestmentNewAssetWizard(),
                        ),
                      ),
                      icon: const Icon(Icons.add),
                      label: const Text(
                        '+ Aset Baru',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _summaryMetric(String label, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withOpacity(0.7),
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            color: color,
            fontSize: 16,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }
}

class _AssetCard extends StatelessWidget {
  final InvestmentAssetSummary item;
  final bool isPrivacy;
  final String Function(int) fmt;
  final VoidCallback onTap;

  const _AssetCard({
    required this.item,
    required this.isPrivacy,
    required this.fmt,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final acc = item.account;
    final isProfit = item.profitLoss >= 0;
    final plColor = isProfit ? Colors.green.shade700 : Colors.red.shade700;
    final updatedLabel = item.lastValuationDate != null
        ? 'Diperbarui ${DateFormat('d MMM', 'id_ID').format(item.lastValuationDate!)}'
        : 'Belum diperbarui';

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      acc.platform != null && acc.platform!.isNotEmpty
                          ? '${acc.name} • ${acc.platform}'
                          : acc.name,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                  ),
                  if (item.isInProcess)
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: Colors.amber.shade100,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Dalam proses',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: Colors.amber.shade900,
                        ),
                      ),
                    ),
                ],
              ),
              if (acc.quantity != null) ...[
                const SizedBox(height: 4),
                Text(
                  isPrivacy
                      ? '•••• ${acc.unit ?? ''}'.trim()
                      : formatInvestmentQty(acc.quantity!, acc.unit),
                  style: const TextStyle(
                    fontSize: 13,
                    color: Colors.black54,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Modal',
                          style:
                              TextStyle(fontSize: 11, color: Colors.black54)),
                      Text(fmt(item.modal),
                          style: const TextStyle(fontWeight: FontWeight.w600)),
                    ],
                  ),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      const Text('Nilai Pasar',
                          style:
                              TextStyle(fontSize: 11, color: Colors.black54)),
                      Text(fmt(item.marketValue),
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    isPrivacy
                        ? 'Untung/Rugi: •••'
                        : '${isProfit ? '+' : ''}${currency.format(item.profitLoss)} (${item.profitLossPercent.toStringAsFixed(1)}%)',
                    style: TextStyle(
                      color: plColor,
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    updatedLabel,
                    style: const TextStyle(
                      fontSize: 11,
                      color: Colors.black54,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
