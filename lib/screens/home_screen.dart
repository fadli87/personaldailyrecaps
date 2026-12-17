import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../providers/recap_providers.dart';
import '../services/sync_service.dart';
import 'cash_audit_screen.dart';
import 'dashboard_screen.dart';
import 'report_screen.dart';
import 'profile_screen.dart';
import 'pin_lock_screen.dart';
import 'rencana_screen.dart';
import 'finance/finance_home_screen.dart';
import '../providers/finance_providers.dart';
import '../providers/task_providers.dart';

final currency =
    NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);
final dateFmt = DateFormat('EEEE, d MMM yyyy', 'id_ID');

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen>
    with WidgetsBindingObserver {
  bool _isLockScreenShowing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    Future.microtask(
      () => ref.read(taskServiceProvider).rescheduleNotifications(),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkAndShowPinLock();
    }
  }

  Future<void> _checkAndShowPinLock() async {
    if (_isLockScreenShowing) return;

    final prefs = await SharedPreferences.getInstance();
    final isPinEnabled = prefs.getBool('pin_lock_enabled') ?? false;
    final hasPin = prefs.getString('app_pin') != null;

    if (isPinEnabled && hasPin) {
      setState(() {
        _isLockScreenShowing = true;
      });
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => const PinLockScreen(mode: PinMode.normalLock),
        ),
      );
      setState(() {
        _isLockScreenShowing = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentIndex = ref.watch(homeTabProvider);

    const List<Widget> pages = [
      // Halaman 0: Dashboard Eksekutif (100% Ledger)
      DashboardScreen(),
      // Halaman 1: Audit Kas (Pengganti Rekap Harian — Keputusan 1 Des 2026)
      CashAuditScreen(),
      // Halaman 2: Laporan Periodik & Ekspor (100% Ledger)
      ReportScreen(),
      // Halaman 3: Modul Keuangan & Kendaraan (Satu Jalur Transaksi)
      FinanceHomeScreen(),
      // Halaman 4: Rencana & Tugas Harian (Tahap 6)
      RencanaScreen(),
      // Halaman 5: Profil & Keamanan
      ProfileScreen(),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(
          currentIndex == 0
              ? 'Dashboard Eksekutif'
              : (currentIndex == 1
                  ? 'Audit Kas'
                  : (currentIndex == 2
                      ? 'Laporan Bulanan & Ekspor'
                      : (currentIndex == 3
                          ? 'Keuangan & Kendaraan'
                          : (currentIndex == 4
                              ? 'Rencana & Tugas'
                              : 'Profil & Keamanan')))),
        ),
        actions: (currentIndex == 0 || currentIndex == 1 || currentIndex == 3)
            ? [
                IconButton(
                  icon: const Icon(Icons.refresh),
                  tooltip: 'Sinkronisasi Data',
                  onPressed: () async {
                    if (!context.mounted) return;
                    final scaffold = ScaffoldMessenger.of(context);
                    scaffold.showSnackBar(
                      const SnackBar(
                          content:
                              Text('Sinkronisasi data sedang berjalan...')),
                    );
                    try {
                      await SyncService.sync();
                      ref.invalidate(monthSummaryProvider);
                      ref.invalidate(accountBalancesProvider);
                      ref.invalidate(cashWalletSnapshotProvider);
                      ref.invalidate(cashAuditsProvider);
                      ref.invalidate(dashboardLedgerProvider);
                      ref.invalidate(serviceDueProvider);
                      ref.invalidate(vehiclesProvider);
                      ref.invalidate(syncStatusProvider);
                      ref.invalidate(goalsProvider);
                      ref.invalidate(todayTasksProvider);
                      ref.invalidate(todayTaskSummaryProvider);
                      await ref
                          .read(taskServiceProvider)
                          .rescheduleNotifications();
                      scaffold.showSnackBar(
                        const SnackBar(
                            content: Text('Sinkronisasi data sukses!')),
                      );
                    } catch (e) {
                      ref.invalidate(syncStatusProvider);
                      scaffold.showSnackBar(
                        SnackBar(content: Text('Sinkronisasi gagal: $e')),
                      );
                    }
                  },
                )
              ]
            : null,
      ),
      body: pages[currentIndex],
      bottomNavigationBar: BottomNavigationBar(
        type: BottomNavigationBarType.fixed,
        currentIndex: currentIndex,
        onTap: (index) {
          ref.read(homeTabProvider.notifier).change(index);
          ref.invalidate(syncStatusProvider);
          if (index == 0) {
            ref.invalidate(dashboardLedgerProvider);
            ref.invalidate(accountBalancesProvider);
            ref.invalidate(goalsProvider);
            ref.invalidate(todayTaskSummaryProvider);
          } else if (index == 1) {
            ref.invalidate(cashWalletSnapshotProvider);
            ref.invalidate(cashAuditsProvider);
            ref.invalidate(accountBalancesProvider);
          } else if (index == 3) {
            ref.invalidate(monthSummaryProvider);
            ref.invalidate(accountBalancesProvider);
            ref.invalidate(dashboardLedgerProvider);
            ref.invalidate(serviceDueProvider);
            ref.invalidate(vehiclesProvider);
            ref.invalidate(goalsProvider);
          } else if (index == 4) {
            ref.invalidate(todayTasksProvider);
            ref.invalidate(todayTaskSummaryProvider);
          }
        },
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.dashboard_outlined),
            activeIcon: Icon(Icons.dashboard),
            label: 'Dashboard',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.fact_check_outlined),
            activeIcon: Icon(Icons.fact_check),
            label: 'Audit Kas',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.assessment_outlined),
            activeIcon: Icon(Icons.assessment),
            label: 'Laporan',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.account_balance_wallet_outlined),
            activeIcon: Icon(Icons.account_balance_wallet),
            label: 'Keuangan',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.event_note_outlined),
            activeIcon: Icon(Icons.event_note),
            label: 'Rencana',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.person_outline),
            activeIcon: Icon(Icons.person),
            label: 'Profil',
          ),
        ],
      ),
    );
  }
}
