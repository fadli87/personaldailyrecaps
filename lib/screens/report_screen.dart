import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import '../providers/recap_providers.dart';
import '../providers/finance_providers.dart';
import '../services/finance_report_service.dart';
import '../models/saldo_mutation.dart';
import '../models/vehicle.dart';
import 'finance/vehicle_log_sheet.dart';
import 'home_screen.dart' show currency;

class ReportScreen extends ConsumerStatefulWidget {
  const ReportScreen({super.key});

  @override
  ConsumerState<ReportScreen> createState() => _ReportScreenState();
}

class _ReportScreenState extends ConsumerState<ReportScreen> {
  late DateTime _startDate;
  late DateTime _endDate;

  bool _isLoading = true;
  LedgerPeriodReport? _ledgerReport;
  List<VehicleTelemetrySummary> _perVehicleTelemetry = [];
  List<Vehicle> _vehicles = [];
  String? _selectedDailyVehicleId;
  VehicleDailyReport? _vehicleDailyReport;
  Map<String, double> _platformData = {};
  String? _error;

  List<SaldoMutation> _mutations = [];

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _startDate = DateTime(now.year, now.month, 1);
    _endDate = DateTime(now.year, now.month + 1, 0);

    Future.microtask(() => _loadData());
  }

  Future<void> _loadData() async {
    setState(() {
      _isLoading = true;
      _error = null;
    });
    try {
      final service = ref.read(recapServiceProvider);
      final reportService = ref.read(financeReportServiceProvider);
      final ledgerService = ref.read(ledgerServiceProvider);
      final ledgerReport =
          await reportService.getPeriodReport(_startDate, _endDate);
      final perVehicle =
          await reportService.getPerVehicleTelemetry(_startDate, _endDate);
      final vehicles = await ledgerService.getVehicles();
      final vehicleDaily = await reportService.getVehicleDailyReport(
        _startDate,
        _endDate,
        vehicleId: _selectedDailyVehicleId,
      );
      final selectedAcc = ref.read(selectedAccountProvider);
      final mutations =
          await service.getWalletMutations(selectedAcc, _startDate, _endDate);
      setState(() {
        _ledgerReport = ledgerReport;
        _perVehicleTelemetry = perVehicle;
        _vehicles = vehicles;
        _vehicleDailyReport = vehicleDaily;
        _platformData = ledgerReport.incomeByCategory;
        _mutations = mutations;
        _isLoading = false;
      });
    } catch (e) {
      setState(() {
        _isLoading = false;
        _error = e.toString();
      });
    }
  }

  void _selectPreset(String preset) {
    final now = DateTime.now();
    setState(() {
      if (preset == 'bulan_ini') {
        _startDate = DateTime(now.year, now.month, 1);
        _endDate = DateTime(now.year, now.month + 1, 0);
      } else if (preset == 'bulan_lalu') {
        _startDate = DateTime(now.year, now.month - 1, 1);
        _endDate = DateTime(now.year, now.month, 0);
      } else if (preset == '7_hari') {
        _startDate = now.subtract(const Duration(days: 6));
        _endDate = now;
      } else if (preset == '30_hari') {
        _startDate = now.subtract(const Duration(days: 29));
        _endDate = now;
      }
    });
    _loadData();
  }

  Future<void> _selectCustomRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
      initialDateRange: DateTimeRange(start: _startDate, end: _endDate),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            appBarTheme: const AppBarTheme(
              backgroundColor: Colors.white,
              foregroundColor: Colors.black87,
              elevation: 0,
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() {
        _startDate = picked.start;
        _endDate = picked.end;
      });
      _loadData();
    }
  }

  Future<void> _exportToCSV() async {
    try {
      final ledgerService = ref.read(ledgerServiceProvider);
      final accounts = await ledgerService.getAccounts();
      final accNames = {for (final a in accounts) a.id: a.name};
      final txs = await ledgerService.getTransactions(
        startDate: _startDate,
        endDate: _endDate,
      );

      String esc(String? v) => (v ?? '').replaceAll('"', '""');

      // 1. Generate CSV Data (100% berbasis Ledger)
      final csv = StringBuffer();

      // Section 1: Ringkasan Arus Kas Harian
      csv.writeln('"LAPORAN RINGKASAN HARIAN (LEDGER)"');
      csv.writeln('"Tanggal","Total Pemasukan","Total Pengeluaran","Laba Bersih"');
      final dailyPoints = _ledgerReport?.dailyPoints ?? const [];
      for (final p in dailyPoints) {
        final dateStr = DateFormat('yyyy-MM-dd').format(p.date);
        csv.writeln('"$dateStr","${p.income}","${p.expense}","${p.net}"');
      }

      csv.writeln();
      csv.writeln();

      // Section 2: Detail Transaksi Ledger
      csv.writeln('"LAPORAN DETAIL TRANSAKSI (LEDGER)"');
      csv.writeln(
          '"Tanggal","Jenis","Kategori","Dompet Sumber","Dompet Tujuan","Nominal","Status","Catatan"');

      for (final t in txs) {
        final dateStr = DateFormat('yyyy-MM-dd').format(t.tanggal);
        final fromName = accNames[t.accountId] ?? t.accountId;
        final toName = t.toAccountId != null
            ? (accNames[t.toAccountId!] ?? t.toAccountId!)
            : '';
        csv.writeln(
            '"$dateStr","${esc(t.kind)}","${esc(t.category)}","${esc(fromName)}","${esc(toName)}","${t.amount}","${esc(t.status)}","${esc(t.note)}"');
      }

      // 2. Save file to Downloads folder
      final dir = await getDownloadsDirectory();
      if (dir == null) {
        throw Exception('Folder Downloads tidak ditemukan');
      }
      final startStr = DateFormat('yyyyMMdd').format(_startDate);
      final endStr = DateFormat('yyyyMMdd').format(_endDate);
      final filePath = '${dir.path}/sf_daily_recap_${startStr}_$endStr.csv';

      final file = File(filePath);
      await file.writeAsString(csv.toString());

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Laporan CSV berhasil disimpan di:\n$filePath'),
          duration: const Duration(seconds: 4),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Gagal mengekspor CSV: $e')),
      );
    }
  }

  void _copyToClipboard(double net, double income, double expense,
      double totalKm, double totalLiter, double efisiensi) {
    final startStr = DateFormat('dd/MM/yyyy').format(_startDate);
    final endStr = DateFormat('dd/MM/yyyy').format(_endDate);

    final buffer = StringBuffer();
    buffer.writeln('📊 LAPORAN KINERJA SF DAILY RECAP');
    buffer.writeln('Periode: $startStr s/d $endStr');
    buffer.writeln('----------------------------------');
    buffer.writeln('Laba Bersih      : ${currency.format(net)}');
    buffer.writeln('Total Pemasukan  : ${currency.format(income)}');
    buffer.writeln('Total Pengeluaran: ${currency.format(expense)}');
    buffer.writeln('----------------------------------');
    buffer.writeln('Performa Kendaraan:');
    buffer.writeln('Jarak Tempuh     : ${totalKm.toStringAsFixed(1)} KM');
    buffer.writeln('Konsumsi BBM     : ${totalLiter.toStringAsFixed(1)} L');
    buffer.writeln('Efisiensi Rata2  : ${efisiensi.toStringAsFixed(1)} KM/L');
    buffer.writeln('----------------------------------');
    buffer.writeln('Kontribusi Pendapatan Platform/Rekening:');

    final totalSales = _platformData.values.fold(0.0, (a, b) => a + b);
    _platformData.forEach((platform, amount) {
      final pct = totalSales > 0 ? (amount / totalSales * 100) : 0.0;
      buffer.writeln(
          '- $platform: ${currency.format(amount)} (${pct.toStringAsFixed(0)}%)');
    });

    Clipboard.setData(ClipboardData(text: buffer.toString()));

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Ringkasan laporan disalin ke clipboard!')),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Listen to changes in tab or account to reload data
    ref.listen<int>(reportTabProvider, (prev, next) {
      _loadData();
    });
    ref.listen<String>(selectedAccountProvider, (prev, next) {
      _loadData();
    });

    final activeTab = ref.watch(reportTabProvider);
    final selectedAccount = ref.watch(selectedAccountProvider);

    final startStr = DateFormat('dd MMM yyyy', 'id_ID').format(_startDate);
    final endStr = DateFormat('dd MMM yyyy', 'id_ID').format(_endDate);

    return Scaffold(
      backgroundColor: Colors.grey.shade50,
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(child: Text('Error: $_error'))
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final isDesktop = constraints.maxWidth > 850;

                    // Semua angka laporan dihitung dari LEDGER (Tahap 1 Poin I), bukan daily_recap
                    final report = _ledgerReport;
                    final double totalIncome =
                        (report?.totalIncome ?? 0).toDouble();
                    final double totalExpense =
                        (report?.totalExpense ?? 0).toDouble();
                    final double totalNet =
                        (report?.netEarning ?? 0).toDouble();
                    final double totalKm = report?.totalKm ?? 0.0;
                    final double totalLiter = report?.totalLiter ?? 0.0;
                    final double efisiensi = report?.efisiensiKmPerLiter ?? 0.0;

                    return ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        // --- PRESET BUTTONS & DATE RANGE SELECTOR ---
                        Card(
                          elevation: 2,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16)),
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Text(
                                  'Filter Periode Laporan',
                                  style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 14),
                                ),
                                const SizedBox(height: 12),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 8,
                                  children: [
                                    _presetButton('Bulan Ini', 'bulan_ini'),
                                    _presetButton('Bulan Lalu', 'bulan_lalu'),
                                    _presetButton('7 Hari Terakhir', '7_hari'),
                                    _presetButton(
                                        '30 Hari Terakhir', '30_hari'),
                                    OutlinedButton.icon(
                                      icon: const Icon(Icons.date_range,
                                          size: 16),
                                      onPressed: _selectCustomRange,
                                      label: const Text('Kustom Range'),
                                    ),
                                  ],
                                ),
                                const Divider(height: 24),
                                Row(
                                  children: [
                                    const Icon(Icons.calendar_today_outlined,
                                        size: 18, color: Colors.black54),
                                    const SizedBox(width: 8),
                                    Text(
                                      '$startStr - $endStr',
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 14,
                                          color: Colors.black87),
                                    ),
                                    const Spacer(),
                                    IconButton(
                                      icon: const Icon(Icons.refresh),
                                      onPressed: _loadData,
                                      tooltip: 'Segarkan Data',
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),

                        // --- TAB SELECTOR ---
                        Center(
                          child: SegmentedButton<int>(
                            segments: const [
                              ButtonSegment<int>(
                                value: 0,
                                label: Text('Ringkasan Kinerja'),
                                icon: Icon(Icons.analytics_outlined),
                              ),
                              ButtonSegment<int>(
                                value: 1,
                                label: Text('Mutasi Rekening'),
                                icon: Icon(Icons.receipt_long_outlined),
                              ),
                              ButtonSegment<int>(
                                value: 2,
                                label: Text('Kendaraan Harian'),
                                icon: Icon(Icons.two_wheeler_outlined),
                              ),
                            ],
                            selected: {activeTab},
                            onSelectionChanged: (set) {
                              ref
                                  .read(reportTabProvider.notifier)
                                  .change(set.first);
                            },
                          ),
                        ),
                        const SizedBox(height: 20),

                        if (activeTab == 0) ...[
                          // --- FINANCIAL KPI SUMMARY ---
                          _buildFinancialGrid(
                              isDesktop, totalNet, totalIncome, totalExpense),
                          const SizedBox(height: 20),

                          // --- VEHICLE FUEL METRICS ---
                          _buildVehicleCard(totalKm, totalLiter, efisiensi),
                          const SizedBox(height: 20),

                          // --- PLATFORM ANALYSIS SECTION ---
                          _buildPlatformCard(),
                          const SizedBox(height: 20),

                          // --- REPORT ACTIONS ---
                          Card(
                            elevation: 2,
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16)),
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'Ekspor & Bagikan Laporan',
                                    style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14),
                                  ),
                                  const SizedBox(height: 16),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: ElevatedButton.icon(
                                          icon: const Icon(Icons.copy),
                                          onPressed: () => _copyToClipboard(
                                              totalNet,
                                              totalIncome,
                                              totalExpense,
                                              totalKm,
                                              totalLiter,
                                              efisiensi),
                                          label:
                                              const Text('Salin Ringkasan WA'),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor:
                                                Colors.green.shade700,
                                            foregroundColor: Colors.white,
                                            padding: const EdgeInsets.symmetric(
                                                vertical: 14),
                                            shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(12)),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: ElevatedButton.icon(
                                          icon: const Icon(
                                              Icons.table_view_outlined),
                                          onPressed: _exportToCSV,
                                          label:
                                              const Text('Ekspor CSV (Excel)'),
                                          style: ElevatedButton.styleFrom(
                                            backgroundColor:
                                                Colors.blue.shade700,
                                            foregroundColor: Colors.white,
                                            padding: const EdgeInsets.symmetric(
                                                vertical: 14),
                                            shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(12)),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ] else if (activeTab == 1) ...[
                          _buildMutationTab(isDesktop, selectedAccount),
                        ] else ...[
                          _buildVehicleDailyTab(isDesktop),
                        ],
                        const SizedBox(height: 24),
                        Center(
                          child: Text(
                            '© 2026 D\'Azhars Studio. All Rights Reserved.',
                            style: TextStyle(
                              fontSize: 11,
                              color: Colors.blueGrey.shade300,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(height: 40),
                      ],
                    );
                  },
                ),
    );
  }

  Widget _buildMutationTab(bool isDesktop, String selectedAccount) {
    final activeAccountsAsync = ref.watch(activeAccountsProvider);
    final activeAccounts = activeAccountsAsync.value ?? [];

    List<Map<String, String>> accountOptions = [];
    if (activeAccounts.isNotEmpty) {
      accountOptions = activeAccounts.map((a) {
        return {
          'value': a.id,
          'label': '${a.name} (${a.kindText})',
        };
      }).toList();
    } else {
      accountOptions = [
        {'value': 'cash', 'label': 'Tunai'},
        {'value': 'shopeefood', 'label': 'ShopeeFood (ShopeePay)'},
        {'value': 'grab_tunai', 'label': 'Grab Tunai'},
        {'value': 'grab_kredit', 'label': 'Grab Kredit'},
        {'value': 'grab_ovo', 'label': 'Grab OVO (OVO)'},
        {'value': 'bca', 'label': 'BCA Utama'},
      ];
    }

    // Pastikan nilai dropdown cocok dengan salah satu value di accountOptions
    String effectiveSelectedVal = selectedAccount;
    if (activeAccounts.isNotEmpty) {
      final matched = activeAccounts.firstWhere(
        (a) => a.id == selectedAccount || a.walletKey == selectedAccount,
        orElse: () => activeAccounts.first,
      );
      effectiveSelectedVal = matched.id;
    } else {
      if (!accountOptions.any((opt) => opt['value'] == selectedAccount)) {
        effectiveSelectedVal = accountOptions.first['value']!;
      }
    }

    double saldoAwal = 0.0;
    double totalMasuk = 0.0;
    double totalKeluar = 0.0;
    double saldoAkhir = 0.0;

    if (_mutations.isNotEmpty) {
      final first = _mutations.firstWhere(
        (m) => m.keterangan == 'Saldo Awal',
        orElse: () => _mutations.first,
      );
      saldoAwal = first.runningBalance;

      for (final m in _mutations) {
        if (m.keterangan != 'Saldo Awal') {
          totalMasuk += m.kredit;
          totalKeluar += m.debit;
        }
      }
      saldoAkhir = _mutations.last.runningBalance;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Card(
          elevation: 2,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                const Text(
                  'Akun Keuangan:',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: effectiveSelectedVal,
                    decoration: const InputDecoration(
                      border: OutlineInputBorder(),
                      contentPadding:
                          EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    ),
                    items: accountOptions.map((opt) {
                      return DropdownMenuItem<String>(
                        value: opt['value'],
                        child: Text(opt['label']!),
                      );
                    }).toList(),
                    onChanged: (val) {
                      if (val != null) {
                        ref.read(selectedAccountProvider.notifier).change(val);
                        _loadData();
                      }
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) {
            final double cardWidth =
                isDesktop ? 200 : (constraints.maxWidth - 12) / 2;
            Widget itemBox(String label, double val, Color col) {
              return Container(
                width: cardWidth,
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.grey.shade200),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Colors.black54),
                    ),
                    const SizedBox(height: 6),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        currency.format(val),
                        style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: col),
                      ),
                    ),
                  ],
                ),
              );
            }

            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                itemBox('Saldo Awal Periode', saldoAwal, Colors.black87),
                itemBox(
                    'Total Mutasi Masuk', totalMasuk, Colors.green.shade700),
                itemBox(
                    'Total Mutasi Keluar', totalKeluar, Colors.red.shade700),
                itemBox(
                    'Saldo Akhir Periode', saldoAkhir, const Color(0xFF2E7D32)),
              ],
            );
          },
        ),
        const SizedBox(height: 20),
        Card(
          elevation: 2,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Riwayat Mutasi Saldo',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                    IconButton(
                      icon: const Icon(Icons.copy_all_outlined),
                      tooltip: 'Salin Mutasi ke Clipboard',
                      onPressed: () {
                        final buffer = StringBuffer();
                        buffer.writeln('MUTASI REKENING - $selectedAccount');
                        buffer.writeln(
                            'Periode: ${DateFormat('yyyy-MM-dd').format(_startDate)} s.d. ${DateFormat('yyyy-MM-dd').format(_endDate)}');
                        buffer.writeln(
                            '--------------------------------------------------');
                        buffer.writeln(
                            'Tanggal\tKeterangan\tKeluar (Debit)\tMasuk (Kredit)\tSaldo');
                        for (final m in _mutations) {
                          buffer.writeln(
                              '${DateFormat('yyyy-MM-dd').format(m.tanggal)}\t${m.keterangan}\t${m.debit}\t${m.kredit}\t${m.runningBalance}');
                        }
                        Clipboard.setData(
                            ClipboardData(text: buffer.toString()));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text(
                                  'Mutasi rekening disalin ke clipboard!')),
                        );
                      },
                    ),
                  ],
                ),
                const Divider(),
                if (_mutations.isEmpty)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.symmetric(vertical: 40),
                      child: Text('Tidak ada mutasi saldo dalam periode ini.'),
                    ),
                  )
                else
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ConstrainedBox(
                      constraints:
                          BoxConstraints(minWidth: isDesktop ? 800 : 500),
                      child: DataTable(
                        columnSpacing: 16,
                        columns: const [
                          DataColumn(
                              label: Text('Tanggal',
                                  style:
                                      TextStyle(fontWeight: FontWeight.bold))),
                          DataColumn(
                              label: Text('Keterangan',
                                  style:
                                      TextStyle(fontWeight: FontWeight.bold))),
                          DataColumn(
                              label: Text('Debit (Keluar)',
                                  style:
                                      TextStyle(fontWeight: FontWeight.bold))),
                          DataColumn(
                              label: Text('Kredit (Masuk)',
                                  style:
                                      TextStyle(fontWeight: FontWeight.bold))),
                          DataColumn(
                              label: Text('Saldo Berjalan',
                                  style:
                                      TextStyle(fontWeight: FontWeight.bold))),
                        ],
                        rows: _mutations.map((m) {
                          final isStart = m.keterangan == 'Saldo Awal';
                          return DataRow(
                            cells: [
                              DataCell(Text(DateFormat('dd MMM yyyy', 'id_ID')
                                  .format(m.tanggal))),
                              DataCell(Text(m.keterangan)),
                              DataCell(
                                isStart
                                    ? const Text('-')
                                    : Text(
                                        m.debit > 0
                                            ? currency.format(m.debit)
                                            : '-',
                                        style: TextStyle(
                                          color: m.debit > 0
                                              ? Colors.red.shade700
                                              : null,
                                          fontWeight: m.debit > 0
                                              ? FontWeight.bold
                                              : null,
                                        ),
                                      ),
                              ),
                              DataCell(
                                isStart
                                    ? const Text('-')
                                    : Text(
                                        m.kredit > 0
                                            ? currency.format(m.kredit)
                                            : '-',
                                        style: TextStyle(
                                          color: m.kredit > 0
                                              ? Colors.green.shade700
                                              : null,
                                          fontWeight: m.kredit > 0
                                              ? FontWeight.bold
                                              : null,
                                        ),
                                      ),
                              ),
                              DataCell(
                                Text(
                                  currency.format(m.runningBalance),
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                            ],
                          );
                        }).toList(),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _presetButton(String text, String value) {
    return ActionChip(
      label: Text(text),
      onPressed: () => _selectPreset(value),
      backgroundColor: Colors.white,
      elevation: 1,
    );
  }

  Widget _buildFinancialGrid(
      bool isDesktop, double net, double income, double expense) {
    final items = [
      _KpiItem('Laba Bersih', net, Icons.payments, const Color(0xFF2E7D32)),
      _KpiItem('Total Pemasukan', income, Icons.arrow_upward,
          const Color(0xFF4CAF50)),
      _KpiItem('Total Pengeluaran', expense, Icons.arrow_downward,
          const Color(0xFFD32F2F)),
    ];

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: isDesktop ? 3 : 1,
        crossAxisSpacing: 16,
        mainAxisSpacing: 16,
        childAspectRatio: isDesktop ? 2.5 : 3.5,
      ),
      itemCount: items.length,
      itemBuilder: (_, i) => _buildCard(items[i]),
    );
  }

  Widget _buildCard(_KpiItem kpi) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(0.04),
              blurRadius: 10,
              offset: const Offset(0, 2)),
        ],
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                    color: kpi.color.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8)),
                child: Icon(kpi.icon, color: kpi.color, size: 18),
              ),
              const SizedBox(width: 12),
              Text(
                kpi.label.toUpperCase(),
                style: const TextStyle(
                    color: Colors.black54,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.5),
              ),
            ],
          ),
          const Spacer(),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              currency.format(kpi.value),
              style: const TextStyle(
                  color: Colors.black87,
                  fontSize: 24,
                  fontWeight: FontWeight.w900),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVehicleCard(
      double totalKm, double totalLiter, double efisiensi) {
    final isPrivacy = ref.watch(privacyModeProvider);
    final list = _perVehicleTelemetry;
    final combinedKm = list.fold<double>(0.0, (s, e) => s + e.distanceKm);
    final combinedCost =
        list.fold<int>(0, (s, e) => s + e.fuelCost + e.serviceCost);

    return Container(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1E293B), Color(0xFF0F172A)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withOpacity(0.1),
              blurRadius: 10,
              offset: const Offset(0, 2)),
        ],
      ),
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'PERFORMA KENDARAAN PER MOTOR',
            style: TextStyle(
                color: Colors.white54,
                fontSize: 11,
                fontWeight: FontWeight.bold,
                letterSpacing: 1),
          ),
          const SizedBox(height: 14),
          if (list.isEmpty)
            const Text('Belum ada data kendaraan.',
                style: TextStyle(color: Colors.white70, fontSize: 12))
          else ...[
            for (final v in list) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white.withOpacity(0.06),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          v.vehicleName,
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                        Text(
                          'Biaya BBM: ${isPrivacy ? 'Rp ••••••' : currency.format(v.fuelCost)}',
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 11),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        _vehicleItem(Icons.speed,
                            '${v.distanceKm.toStringAsFixed(1)} KM', 'Jarak'),
                        _vehicleItem(Icons.local_gas_station,
                            '${v.fuelLiters.toStringAsFixed(1)} L', 'BBM'),
                        _vehicleItem(
                          Icons.eco,
                          v.efficiencyKmPerLiter != null
                              ? '${v.efficiencyKmPerLiter!.toStringAsFixed(1)} KM/L'
                              : '-',
                          'Efisiensi',
                          color: Colors.greenAccent,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            if (list.length > 1)
              Text(
                'Total gabungan: ${combinedKm.toStringAsFixed(1)} km • Biaya kendaraan ${isPrivacy ? 'Rp ••••••' : currency.format(combinedCost)}',
                style: const TextStyle(color: Colors.white54, fontSize: 11),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildVehicleDailyTab(bool isDesktop) {
    final isPrivacy = ref.watch(privacyModeProvider);
    final report = _vehicleDailyReport;
    String fmtRp(int v) => isPrivacy ? 'Rp ••••••' : currency.format(v);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card(
          elevation: 2,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Filter Kendaraan',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    ElevatedButton.icon(
                      icon: const Icon(Icons.download_outlined, size: 18),
                      label: const Text('Ekspor CSV'),
                      onPressed: report == null || report.rows.isEmpty
                          ? null
                          : _exportVehicleDailyCsv,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.blue.shade700,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: const Text('Semua'),
                      selected: _selectedDailyVehicleId == null,
                      onSelected: (_) {
                        setState(() => _selectedDailyVehicleId = null);
                        _loadData();
                      },
                    ),
                    ..._vehicles.map((v) => ChoiceChip(
                          label: Text(v.name),
                          selected: _selectedDailyVehicleId == v.id,
                          onSelected: (_) {
                            setState(() => _selectedDailyVehicleId = v.id);
                            _loadData();
                          },
                        )),
                  ],
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          elevation: 2,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: report == null || report.rows.isEmpty
                ? const Padding(
                    padding: EdgeInsets.symmetric(vertical: 28),
                    child: Center(
                      child: Text(
                        'Belum ada log km, pengisian BBM, atau servis pada periode ini.',
                        style: TextStyle(color: Colors.grey),
                      ),
                    ),
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: DataTable(
                          columnSpacing: 14,
                          columns: [
                            const DataColumn(label: Text('Tanggal')),
                            if (_selectedDailyVehicleId == null)
                              const DataColumn(label: Text('Motor')),
                            const DataColumn(label: Text('Odo Akhir')),
                            const DataColumn(label: Text('Odo isi BBM')),
                            const DataColumn(label: Text('Km Hari')),
                            const DataColumn(label: Text('BBM (L)')),
                            const DataColumn(label: Text('Biaya BBM')),
                            const DataColumn(label: Text('Servis')),
                            const DataColumn(label: Text('Catatan')),
                            const DataColumn(label: Text('Status')),
                          ],
                          rows: [
                            ...report.rows.map((r) {
                              final dateText =
                                  DateFormat('dd/MM/yy').format(r.tanggal);
                              final srvText = r.serviceNames.isEmpty
                                  ? '-'
                                  : '${r.serviceNames.join(', ')} (${fmtRp(r.serviceCost)})';
                              return DataRow(
                                onSelectChanged: (_) async {
                                  final v = _vehicles.firstWhere(
                                    (veh) => veh.id == r.vehicleId,
                                    orElse: () => Vehicle.create(
                                        name: r.vehicleName),
                                  );
                                  final updated =
                                      await showModalBottomSheet<bool>(
                                    context: context,
                                    isScrollControlled: true,
                                    shape: const RoundedRectangleBorder(
                                      borderRadius: BorderRadius.vertical(
                                          top: Radius.circular(20)),
                                    ),
                                    builder: (_) => VehicleLogSheet(
                                      vehicle: v,
                                      existingLog: r.rawLog,
                                    ),
                                  );
                                  if (updated == true) _loadData();
                                },
                                cells: [
                                  DataCell(Text(dateText)),
                                  if (_selectedDailyVehicleId == null)
                                    DataCell(Text(r.vehicleName)),
                                  DataCell(Text(r.odoEnd != null
                                      ? r.odoEnd!.toStringAsFixed(0)
                                      : '-')),
                                  DataCell(Text(r.fuelOdometer != null &&
                                          r.fuelOdometer! > 0
                                      ? r.fuelOdometer!.toStringAsFixed(0)
                                      : '-')),
                                  DataCell(Text(r.kmDaily != null
                                      ? r.kmDaily!.toStringAsFixed(1)
                                      : '-')),
                                  DataCell(Text(r.fuelLiters > 0
                                      ? r.fuelLiters.toStringAsFixed(2)
                                      : '-')),
                                  DataCell(Text(r.fuelCost > 0
                                      ? fmtRp(r.fuelCost)
                                      : '-')),
                                  DataCell(Text(srvText)),
                                  DataCell(
                                      Text(r.note.isEmpty ? '-' : r.note)),
                                  DataCell(
                                    r.hasAnomaly
                                        ? Tooltip(
                                            message: r.anomalies.join('\n'),
                                            child: const Icon(
                                              Icons.warning_amber_rounded,
                                              color: Colors.orange,
                                              size: 20,
                                            ),
                                          )
                                        : (r.hasInfo
                                            ? Tooltip(
                                                message: r.infos.join('\n'),
                                                child: const Icon(
                                                  Icons.info_outline,
                                                  color: Colors.blueGrey,
                                                  size: 19,
                                                ),
                                              )
                                            : const Text('-')),
                                  ),
                                ],
                              );
                            }),
                          ],
                        ),
                      ),
                      const Divider(height: 24),
                      Wrap(
                        spacing: 16,
                        runSpacing: 8,
                        children: [
                          Text(
                            'Total Km: ${report.totalKm.toStringAsFixed(1)} km',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            'Total BBM: ${report.totalLiters.toStringAsFixed(2)} L',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            'Total Biaya BBM: ${fmtRp(report.totalFuelCost)}',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            'Rata-rata Biaya/km: ${report.avgCostPerKm != null ? fmtRp(report.avgCostPerKm!) : '-'}',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                          Text(
                            'Efisiensi Periode: ${report.periodEfficiencyKmPerLiter != null ? '${report.periodEfficiencyKmPerLiter!.toStringAsFixed(1)} km/L' : '-'}',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF2E7D32)),
                          ),
                        ],
                      ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }

  Future<void> _exportVehicleDailyCsv() async {
    final report = _vehicleDailyReport;
    if (report == null) return;
    final csv = report.toCsv();
    final vehicleLabel = _selectedDailyVehicleId == null
        ? 'semua'
        : _vehicles
            .firstWhere((v) => v.id == _selectedDailyVehicleId,
                orElse: () => Vehicle.create(name: 'motor'))
            .name
            .toLowerCase()
            .replaceAll(' ', '_');
    final startStr = DateFormat('yyyyMMdd').format(_startDate);
    final endStr = DateFormat('yyyyMMdd').format(_endDate);
    final fileName = 'kendaraan_harian_${vehicleLabel}_${startStr}_$endStr.csv';

    try {
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}${Platform.pathSeparator}$fileName');
      await file.writeAsString(csv);
      await Clipboard.setData(ClipboardData(text: csv));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('CSV tersimpan ke ${file.path} & disalin ke clipboard'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      await Clipboard.setData(ClipboardData(text: csv));
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('CSV disalin ke clipboard (gagal tulis file: $e)'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  Widget _vehicleItem(IconData icon, String value, String label,
      {Color color = Colors.white}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color.withOpacity(0.8), size: 22),
        const SizedBox(height: 6),
        Text(value,
            style: TextStyle(
                color: color, fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 2),
        Text(label,
            style: const TextStyle(color: Colors.white54, fontSize: 10)),
      ],
    );
  }

  Widget _buildPlatformCard() {
    final totalSales = _platformData.values.fold(0.0, (a, b) => a + b);

    final colors = [
      const Color(0xFF2E7D32),
      const Color(0xFF1565C0),
      const Color(0xFFF9A825),
      const Color(0xFFD84315),
      const Color(0xFFAD1457),
      const Color(0xFF4527A0),
    ];

    int colorIdx = 0;

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Kontribusi Pendapatan per Platform / Rekening',
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: Colors.black87),
            ),
            const SizedBox(height: 16),
            if (_platformData.isEmpty)
              const Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 24),
                  child:
                      Text('Tidak ada pendapatan platform pada periode ini.'),
                ),
              )
            else
              ..._platformData.entries.map((entry) {
                final color = colors[colorIdx % colors.length];
                colorIdx++;
                final pct = totalSales > 0 ? (entry.value / totalSales) : 0.0;

                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 10.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Row(
                            children: [
                              Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                      color: color, shape: BoxShape.circle)),
                              const SizedBox(width: 8),
                              Text(entry.key,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13)),
                            ],
                          ),
                          Text(
                            '${currency.format(entry.value)} (${(pct * 100).toStringAsFixed(0)}%)',
                            style: const TextStyle(
                                fontWeight: FontWeight.bold, fontSize: 13),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: pct,
                          color: color,
                          backgroundColor: Colors.grey.shade100,
                          minHeight: 6,
                        ),
                      ),
                    ],
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

class _KpiItem {
  final String label;
  final double value;
  final IconData icon;
  final Color color;

  _KpiItem(this.label, this.value, this.icon, this.color);
}
