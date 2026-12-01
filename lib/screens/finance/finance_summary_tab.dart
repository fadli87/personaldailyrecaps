import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../providers/finance_providers.dart';
import '../../services/sync_service.dart';
import '../home_screen.dart' show currency;
import '../fuel_filling_sheet.dart';
import 'goal_list_screen.dart';
import 'transaction_form_sheet.dart';
import 'vehicle_log_sheet.dart';

class FinanceSummaryTab extends ConsumerWidget {
  final void Function(int tabIndex) onNavigateToTab;

  const FinanceSummaryTab({
    super.key,
    required this.onNavigateToTab,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedMonth = ref.watch(financeMonthProvider);
    final summaryAsync = ref.watch(monthSummaryProvider);
    final accountBalancesAsync = ref.watch(accountBalancesProvider);
    final serviceDueAsync = ref.watch(serviceDueProvider);
    final vehiclesAsync = ref.watch(vehiclesProvider);

    final monthFormat = DateFormat('MMMM yyyy', 'id_ID');

    return RefreshIndicator(
      color: const Color(0xFF2E7D32),
      onRefresh: () async {
        try {
          await SyncService.sync();
        } catch (_) {}
        ref.invalidate(monthSummaryProvider);
        ref.invalidate(accountBalancesProvider);
        ref.invalidate(serviceDueProvider);
        ref.invalidate(vehiclesProvider);
      },
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
        children: [
          // --- PEMILIH BULAN ---
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(0.04),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () {
                    ref.read(financeMonthProvider.notifier).previousMonth();
                  },
                ),
                Text(
                  monthFormat.format(selectedMonth),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF0F172A),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () {
                    ref.read(financeMonthProvider.notifier).nextMonth();
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // --- KARTU SALDO KAS & TOTAL REKENING ---
          _buildLiquidityCard(context, accountBalancesAsync),
          const SizedBox(height: 16),

          // --- AKSI CEPAT ---
          _buildQuickActions(context, ref, vehiclesAsync),
          const SizedBox(height: 16),

          // --- TARGET KEUANGAN AKTIF ---
          _buildGoalsSummaryCard(context, ref),
          const SizedBox(height: 16),

          // --- RINGKASAN DATA FINANSIAL BULAN INI ---
          summaryAsync.when(
            loading: () => const Center(
              child: Padding(
                padding: EdgeInsets.all(32.0),
                child: CircularProgressIndicator(),
              ),
            ),
            error: (e, _) => Card(
              color: Colors.red.shade50,
              child: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Text('Gagal memuat ringkasan keuangan: $e'),
              ),
            ),
            data: (summary) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // 1. Profit per Pekerjaan
                  _buildProfitBreakdownCard(context, summary),
                  const SizedBox(height: 16),

                  // 2. Komisi Belum Cair (Jika ada)
                  if (summary.pendingIncome > 0) ...[
                    _buildPendingIncomeCard(
                        context, ref, summary.pendingIncome),
                    const SizedBox(height: 16),
                  ],

                  // 3. Efisiensi & Telemetri
                  _buildEfficiencyCard(context, summary),
                  const SizedBox(height: 16),
                ],
              );
            },
          ),

          // --- REMINDER SERVIS KENDARAAN JATUH TEMPO ---
          _buildServiceDueCard(context, serviceDueAsync),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildLiquidityCard(
    BuildContext context,
    AsyncValue<List<dynamic>> accountsAsync,
  ) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1B5E20), Color(0xFF2E7D32), Color(0xFF388E3C)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2E7D32).withOpacity(0.3),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Saldo Kas & Rekening',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              InkWell(
                onTap: () => onNavigateToTab(2), // Buka tab rekening
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white24,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'Rekening',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.bold),
                      ),
                      Icon(Icons.arrow_forward_ios,
                          color: Colors.white, size: 10),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          accountsAsync.when(
            loading: () =>
                const Text('Memuat...', style: TextStyle(color: Colors.white)),
            error: (e, _) =>
                Text('Error: $e', style: const TextStyle(color: Colors.white)),
            data: (accounts) {
              int total = 0;
              for (final a in accounts) {
                total += (a.balance as int);
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Total Likuiditas Seluruh Dompet',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    currency.format(total),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildGoalsSummaryCard(BuildContext context, WidgetRef ref) {
    final goalsAsync = ref.watch(goalsProvider);

    return goalsAsync.when(
      loading: () => const SizedBox.shrink(),
      error: (_, __) => const SizedBox.shrink(),
      data: (goals) {
        if (goals.isEmpty) return const SizedBox.shrink();
        final g = goals.firstWhere(
          (item) => item.showOnHome && item.status == 'active',
          orElse: () => goals.first,
        );

        final target = g.targetAmount ?? 0;
        final current = g.currentAmount;
        final progress = target > 0 ? (current / target).clamp(0.0, 1.0) : 0.0;
        final percent = (progress * 100).toStringAsFixed(1);
        final isDone = current >= target && target > 0;

        return Card(
          elevation: 2,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const GoalListScreen()),
              );
            },
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(
                            isDone ? Icons.check_circle : Icons.flag,
                            color: isDone
                                ? const Color(0xFF16A34A)
                                : const Color(0xFF2E7D32),
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            g.name,
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          Text(
                            '$percent%',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: isDone
                                  ? const Color(0xFF16A34A)
                                  : const Color(0xFF2E7D32),
                            ),
                          ),
                          const Icon(Icons.chevron_right,
                              size: 18, color: Colors.grey),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (g.linkedAccountIds.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Text(
                        'Belum ada dompet tertaut — ketuk untuk memilih dompet',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Colors.amber.shade900,
                        ),
                      ),
                    ),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: progress,
                      minHeight: 8,
                      backgroundColor: Colors.grey.shade200,
                      color: isDone
                          ? const Color(0xFF16A34A)
                          : const Color(0xFF2E7D32),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'Terkumpul: ${currency.format(current)}',
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF2E7D32)),
                      ),
                      Text(
                        'Target: ${currency.format(target)}',
                        style: TextStyle(
                            fontSize: 12, color: Colors.grey.shade600),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildQuickActions(
    BuildContext context,
    WidgetRef ref,
    AsyncValue<List<dynamic>> vehiclesAsync,
  ) {
    return Row(
      children: [
        // Catat Komisi
        Expanded(
          child: _buildActionBtn(
            icon: Icons.payments,
            color: const Color(0xFF2E7D32),
            label: 'Catat Komisi',
            onTap: () {
              showModalBottomSheet(
                context: context,
                isScrollControlled: true,
                backgroundColor: Colors.white,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
                ),
                builder: (_) => const TransactionFormSheet(
                  initialKind: 'income',
                  initialActivity: 'kanvasing',
                ),
              );
            },
          ),
        ),
        const SizedBox(width: 10),

        // Catat BBM
        Expanded(
          child: _buildActionBtn(
            icon: Icons.local_gas_station,
            color: Colors.orange.shade800,
            label: 'Catat BBM',
            onTap: () {
              showFuelFillingSheet(context, null);
            },
          ),
        ),
        const SizedBox(width: 10),

        // Km Hari Ini
        Expanded(
          child: _buildActionBtn(
            icon: Icons.speed,
            color: Colors.blue.shade700,
            label: 'Km Hari Ini',
            onTap: () {
              vehiclesAsync.whenData((vehicles) {
                if (vehicles.isEmpty) {
                  onNavigateToTab(3); // Arahkan ke tab motor
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content: Text('Tambahkan motor terlebih dahulu.')),
                  );
                  return;
                }
                showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  backgroundColor: Colors.white,
                  shape: const RoundedRectangleBorder(
                    borderRadius:
                        BorderRadius.vertical(top: Radius.circular(24)),
                  ),
                  builder: (_) => VehicleLogSheet(vehicle: vehicles.first),
                );
              });
            },
          ),
        ),
      ],
    );
  }

  Widget _buildActionBtn({
    required IconData icon,
    required Color color,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(16),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.grey.shade200),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.02),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Column(
          children: [
            Icon(icon, color: color, size: 24),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: Colors.grey.shade800,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProfitBreakdownCard(BuildContext context, dynamic summary) {
    final work = summary.workResult;
    final int gajiPokok = work.gajiPokok as int;
    final int insentifSales = work.insentifSales as int;
    final int penghasilanOjol = work.penghasilanOjol as int;
    final int pemasukanKerjaLain = work.pemasukanKerjaLain as int;
    final int totalPemasukanKerja = work.totalPemasukanKerja as int;
    final int biayaKendaraan = work.biayaKendaraan as int;
    final int hasilBersih = work.hasilKerjaBersih as int;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Hasil Kerja & Operasional',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: Color(0xFF0F172A),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.info_outline,
                    size: 20, color: Colors.blueGrey),
                onPressed: () {
                  showDialog(
                    context: context,
                    builder: (ctx) => AlertDialog(
                      title: const Text('Rumus Hasil Kerja'),
                      content: const Text(
                        'Hasil Kerja = Pemasukan Kerja (Gaji Pokok, Insentif Sales, Ojol ShopeeFood/Grab, Tip Ojol, kategori kerja kustom) − Biaya Kendaraan (BBM, Servis, Parkir/Tol).\n\nDideteksi berdasarkan kategori transaksi. Transfer, Selisih Kas, dan Pembayaran Hutang dikecualikan.',
                      ),
                      actions: [
                        TextButton(
                          onPressed: () => Navigator.pop(ctx),
                          child: const Text('Mengerti'),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFFF1F5F9),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              children: [
                if (gajiPokok > 0) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Gaji Pokok',
                          style: TextStyle(
                              fontSize: 12, color: Colors.grey.shade700)),
                      Text(
                        currency.format(gajiPokok),
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF2E7D32)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                ],
                if (insentifSales > 0) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Insentif Sales',
                          style: TextStyle(
                              fontSize: 12, color: Colors.grey.shade700)),
                      Text(
                        currency.format(insentifSales),
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF2E7D32)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                ],
                if (penghasilanOjol > 0) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Penghasilan Ojol',
                          style: TextStyle(
                              fontSize: 12, color: Colors.grey.shade700)),
                      Text(
                        currency.format(penghasilanOjol),
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF2E7D32)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ],
                if (pemasukanKerjaLain > 0) ...[
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Pemasukan Kerja Lainnya',
                          style: TextStyle(
                              fontSize: 12, color: Colors.grey.shade700)),
                      Text(
                        currency.format(pemasukanKerjaLain),
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF2E7D32)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                ],
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Total Pemasukan Kerja',
                        style: TextStyle(fontWeight: FontWeight.w600)),
                    Text(
                      currency.format(totalPemasukanKerja),
                      style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF2E7D32)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text('Biaya Kendaraan (BBM/Servis)',
                        style: TextStyle(fontWeight: FontWeight.w500)),
                    Text(
                      '-${currency.format(biayaKendaraan)}',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, color: Colors.red),
                    ),
                  ],
                ),
                const Divider(height: 20),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Hasil Kerja Bersih',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                    Text(
                      currency.format(hasilBersih),
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 18,
                        color: hasilBersih >= 0
                            ? const Color(0xFF0F172A)
                            : Colors.red.shade700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPendingIncomeCard(
      BuildContext context, WidgetRef ref, int pendingAmount) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.amber.shade50,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.amber.shade300),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(Icons.hourglass_top, color: Colors.amber.shade900, size: 24),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Komisi Belum Cair',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                      color: Colors.amber.shade900,
                    ),
                  ),
                  Text(
                    currency.format(pendingAmount),
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                      color: Colors.amber.shade900,
                    ),
                  ),
                ],
              ),
            ],
          ),
          ElevatedButton(
            onPressed: () =>
                onNavigateToTab(1), // Buka tab transaksi untuk melihat pending
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.amber.shade800,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10)),
            ),
            child:
                const Text('Lihat Transaksi', style: TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }

  Widget _buildEfficiencyCard(BuildContext context, dynamic summary) {
    final biayaPerKm = summary.biayaMotorPerKm as double?;
    final totalKm = (summary.totalKm as double?) ?? 0.0;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Operasional Kendaraan',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.bold,
              color: Color(0xFF0F172A),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _buildMetricItem(
                  title: 'Total Jarak Tempuh',
                  value: totalKm > 0 ? '${totalKm.toStringAsFixed(1)} km' : '-',
                  icon: Icons.speed,
                  color: Colors.blue.shade700,
                ),
              ),
              Expanded(
                child: _buildMetricItem(
                  title: 'Biaya Motor / km',
                  value: biayaPerKm != null
                      ? 'Rp ${biayaPerKm.toStringAsFixed(0)}/km'
                      : '-',
                  icon: Icons.two_wheeler,
                  color: Colors.orange.shade800,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMetricItem({
    required String title,
    required String value,
    required IconData icon,
    required Color color,
  }) {
    return Column(
      children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(height: 6),
        Text(
          value,
          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
        ),
        const SizedBox(height: 2),
        Text(
          title,
          style: TextStyle(fontSize: 11, color: Colors.grey.shade600),
        ),
      ],
    );
  }

  Widget _buildServiceDueCard(
      BuildContext context, AsyncValue<List<dynamic>> serviceDueAsync) {
    return serviceDueAsync.when(
      loading: () => const SizedBox(),
      error: (_, __) => const SizedBox(),
      data: (dueList) {
        final urgentItems = dueList.where((d) => d.isUrgent).toList();
        if (urgentItems.isEmpty) return const SizedBox();

        return InkWell(
          onTap: () => onNavigateToTab(3), // Tab Motor
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.red.shade50,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.red.shade200),
            ),
            child: Row(
              children: [
                Icon(Icons.build_circle, color: Colors.red.shade700, size: 28),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${urgentItems.length} Servis Motor Jatuh Tempo / Segera',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 13,
                          color: Colors.red.shade900,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        urgentItems.map((u) => u.item.name).join(', '),
                        style:
                            TextStyle(fontSize: 12, color: Colors.red.shade800),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                const Icon(Icons.arrow_forward_ios,
                    size: 14, color: Colors.red),
              ],
            ),
          ),
        );
      },
    );
  }
}
