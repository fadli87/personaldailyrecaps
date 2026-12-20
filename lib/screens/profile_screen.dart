import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sqflite/sqflite.dart';
import '../providers/finance_providers.dart';
import '../providers/recap_providers.dart';
import '../services/backup_service.dart';
import '../services/local_db.dart';
import '../services/security_service.dart';
import '../services/sync_service.dart';
import 'pin_lock_screen.dart';
import 'login_screen.dart';
import 'finance/setup_opening_balance_screen.dart';

class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _vehicleCtrl = TextEditingController();

  // Rekening Bank
  final _mandiriAccCtrl = TextEditingController();
  final _mandiriNameCtrl = TextEditingController();
  final _bcaAccCtrl = TextEditingController();
  final _bcaNameCtrl = TextEditingController();

  bool _isPinEnabled = false;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      _nameCtrl.text = prefs.getString('user_name') ?? '';
      _phoneCtrl.text = prefs.getString('user_phone') ?? '';
      _vehicleCtrl.text = prefs.getString('user_vehicle') ?? '';

      _mandiriAccCtrl.text = prefs.getString('bank_mandiri_acc') ?? '';
      _mandiriNameCtrl.text = prefs.getString('bank_mandiri_name') ?? '';
      _bcaAccCtrl.text = prefs.getString('bank_bca_acc') ?? '';
      _bcaNameCtrl.text = prefs.getString('bank_bca_name') ?? '';

      _isPinEnabled = prefs.getBool('pin_lock_enabled') ?? false;
      _isLoading = false;
    });
  }

  Future<void> _saveProfile() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('user_name', _nameCtrl.text.trim());
    await prefs.setString('user_phone', _phoneCtrl.text.trim());
    await prefs.setString('user_vehicle', _vehicleCtrl.text.trim());

    await prefs.setString('bank_mandiri_acc', _mandiriAccCtrl.text.trim());
    await prefs.setString('bank_mandiri_name', _mandiriNameCtrl.text.trim());
    await prefs.setString('bank_bca_acc', _bcaAccCtrl.text.trim());
    await prefs.setString('bank_bca_name', _bcaNameCtrl.text.trim());

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Profil berhasil disimpan'),
          backgroundColor: Color(0xFF2E7D32),
        ),
      );
    }
  }

  Future<void> _togglePinLock(bool value) async {
    final hasPin = await SecurityService.hasPin();

    if (value) {
      // Mengaktifkan kunci PIN
      if (!hasPin) {
        // Belum ada PIN, arahkan ke layar pembuatan PIN baru
        if (!mounted) return;
        final newPin = await Navigator.push<String>(
          context,
          MaterialPageRoute(
            builder: (_) => const PinLockScreen(mode: PinMode.setup),
          ),
        );
        if (newPin != null && newPin.isNotEmpty) {
          // PinLockScreen sudah menyimpan hash + salt melalui SecurityService.savePin
          await SecurityService.setPinLockEnabled(true);
          if (!mounted) return;
          setState(() {
            _isPinEnabled = true;
          });
        } else {
          // Batal membuat PIN
          if (!mounted) return;
          setState(() {
            _isPinEnabled = false;
          });
        }
      } else {
        // PIN sudah ada, langsung aktifkan
        await SecurityService.setPinLockEnabled(true);
        if (!mounted) return;
        setState(() {
          _isPinEnabled = true;
        });
      }
    } else {
      // Menonaktifkan kunci PIN -> butuh verifikasi PIN saat ini terlebih dahulu
      if (!mounted) return;
      final verified = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => const PinLockScreen(mode: PinMode.verify),
        ),
      );
      if (verified == true) {
        await SecurityService.setPinLockEnabled(false);
        if (!mounted) return;
        setState(() {
          _isPinEnabled = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Kunci PIN dinonaktifkan')),
        );
      } else {
        // Verifikasi gagal atau dibatalkan, biarkan switch tetap aktif
        if (!mounted) return;
        setState(() {
          _isPinEnabled = true;
        });
      }
    }
  }

  Future<void> _changePin() async {
    // 1. Verifikasi PIN lama
    if (!mounted) return;
    final verified = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => const PinLockScreen(mode: PinMode.verify),
      ),
    );

    if (verified == true) {
      // 2. Set PIN baru (PinLockScreen menyimpan hash + salt lewat SecurityService.savePin)
      if (!mounted) return;
      final newPin = await Navigator.push<String>(
        context,
        MaterialPageRoute(
          builder: (_) => const PinLockScreen(mode: PinMode.setup),
        ),
      );
      if (newPin != null && newPin.isNotEmpty && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('PIN Keamanan berhasil diperbarui'),
            backgroundColor: Color(0xFF2E7D32),
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _vehicleCtrl.dispose();
    _mandiriAccCtrl.dispose();
    _mandiriNameCtrl.dispose();
    _bcaAccCtrl.dispose();
    _bcaNameCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    final supabaseUser = Supabase.instance.client.auth.currentUser;
    final syncLogs = ref.watch(syncLogsProvider);

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      body: ListView(
        padding: const EdgeInsets.all(16.0),
        children: [
          // CARD PROFIL
          Card(
            color: Colors.white,
            elevation: 1,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const CircleAvatar(
                        backgroundColor: Color(0xFFE2F1E8),
                        radius: 24,
                        child: Icon(Icons.person,
                            color: Color(0xFF2E7D32), size: 28),
                      ),
                      const SizedBox(width: 16),
                      Text(
                        'Profil Pengemudi',
                        style:
                            Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: const Color(0xFF0F172A),
                                ),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Nama Lengkap',
                      prefixIcon: Icon(Icons.person_outline),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Nomor Telepon / WA',
                      prefixIcon: Icon(Icons.phone_outlined),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _vehicleCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Kendaraan / Plat Nomor',
                      prefixIcon: Icon(Icons.directions_car_outlined),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _saveProfile,
                      icon: const Icon(Icons.save),
                      label: const Text('Simpan Profil'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF2E7D32),
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // CARD KEAMANAN
          Card(
            color: Colors.white,
            elevation: 1,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const CircleAvatar(
                        backgroundColor: Color(0xFFFEE2E2),
                        radius: 24,
                        child:
                            Icon(Icons.security, color: Colors.red, size: 24),
                      ),
                      const SizedBox(width: 16),
                      Text(
                        'Keamanan Aplikasi',
                        style:
                            Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: const Color(0xFF0F172A),
                                ),
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  SwitchListTile(
                    activeThumbColor: const Color(0xFF2E7D32),
                    title: const Text(
                      'Kunci PIN Aplikasi',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: const Text(
                        'Minta kode PIN keamanan setiap kali aplikasi dibuka.'),
                    value: _isPinEnabled,
                    onChanged: _togglePinLock,
                    contentPadding: EdgeInsets.zero,
                  ),
                  if (_isPinEnabled) ...[
                    const Divider(height: 16),
                    ListTile(
                      leading: const Icon(Icons.lock_reset,
                          color: Color(0xFF2E7D32)),
                      title: const Text(
                        'Ubah PIN Keamanan',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle:
                          const Text('Ganti kode akses PIN 4-digit Anda.'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: _changePin,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ],
                  const Divider(height: 16),
                  ListTile(
                    leading: const Icon(Icons.account_balance_wallet_outlined,
                        color: Color(0xFF2E7D32)),
                    title: const Text(
                      'Setup Saldo Awal Dompet',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: const Text(
                        'Isi dan kunci saldo awal akun sebagai satu sumber kebenaran.'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                            builder: (_) => const SetupOpeningBalanceScreen()),
                      );
                    },
                    contentPadding: EdgeInsets.zero,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // CARD REKENING BANK
          Card(
            color: Colors.white,
            elevation: 1,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const CircleAvatar(
                        backgroundColor: Color(0xFFEFF6FF),
                        radius: 24,
                        child: Icon(Icons.account_balance,
                            color: Colors.blue, size: 24),
                      ),
                      const SizedBox(width: 16),
                      Text(
                        'Informasi Rekening Bank',
                        style:
                            Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: const Color(0xFF0F172A),
                                ),
                      ),
                    ],
                  ),
                  const Divider(height: 32),
                  const Text(
                    'Bank BCA',
                    style: TextStyle(
                        fontWeight: FontWeight.bold, color: Colors.indigo),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _bcaAccCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Nomor Rekening BCA',
                      prefixIcon: Icon(Icons.credit_card),
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _bcaNameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Nama Pemilik Rekening',
                      prefixIcon: Icon(Icons.badge_outlined),
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // CARD CADANGAN & EKSPOR DATA
          Card(
            color: Colors.white,
            elevation: 1,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const CircleAvatar(
                        backgroundColor: Color(0xFFE8F5E9),
                        radius: 24,
                        child: Icon(Icons.storage_outlined,
                            color: Color(0xFF2E7D32), size: 24),
                      ),
                      const SizedBox(width: 16),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Cadangan Data & Ekspor',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: const Color(0xFF0F172A),
                                ),
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            'Database lokal SQLite & laporan CSV',
                            style:
                                TextStyle(color: Colors.black54, fontSize: 12),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFFFEF3C7),
                      child: Icon(Icons.data_object_outlined,
                          color: Color(0xFFD97706)),
                    ),
                    title: const Text(
                      'Ekspor Cadangan Lokal (JSON)',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    subtitle: const Text(
                      'Simpan seluruh data lokal (transaksi, rekening, motor, target, hutang) dalam format JSON aman',
                      style: TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                    trailing: OutlinedButton(
                      onPressed: _exportLocalBackupJson,
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: const Text('JSON'),
                    ),
                  ),
                  const Divider(height: 16),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFFEFF6FF),
                      child: Icon(Icons.backup_outlined, color: Colors.blue),
                    ),
                    title: const Text(
                      'Cadangkan Database (.db)',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    subtitle: const Text(
                      'Salin dan bagikan file sf_daily_recap.db (berisi semua tabel & data lokal)',
                      style: TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                    trailing: OutlinedButton(
                      onPressed: _backupDatabase,
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: const Text('Cadangkan'),
                    ),
                  ),
                  const Divider(height: 16),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFFF0FDF4),
                      child: Icon(Icons.table_chart_outlined,
                          color: Color(0xFF2E7D32)),
                    ),
                    title: const Text(
                      'Ekspor CSV Transaksi',
                      style:
                          TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    subtitle: const Text(
                      'Unduh data transaksi bulanan (bisa dibuka di Excel / Google Sheets)',
                      style: TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                    trailing: OutlinedButton(
                      onPressed: _exportMonthlyTransactionsCsv,
                      style: OutlinedButton.styleFrom(
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      child: const Text('Ekspor'),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // CARD SINKRONISASI
          Card(
            color: Colors.white,
            elevation: 1,
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          const CircleAvatar(
                            backgroundColor: Color(0xFFEFF6FF),
                            radius: 24,
                            child: Icon(Icons.cloud_sync,
                                color: Colors.blue, size: 24),
                          ),
                          const SizedBox(width: 16),
                          Text(
                            'Supabase Cloud Sync',
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: const Color(0xFF0F172A),
                                ),
                          ),
                        ],
                      ),
                      IconButton(
                        icon:
                            const Icon(Icons.sync_outlined, color: Colors.blue),
                        onPressed: () async {
                          final messenger = ScaffoldMessenger.of(context);
                          final nowStr =
                              DateFormat('HH:mm:ss').format(DateTime.now());
                          ref.read(syncLogsProvider.notifier).addLog(
                              '$nowStr: Memulai sinkronisasi Supabase...');
                          try {
                            await SyncService.sync();
                            final successStr =
                                DateFormat('HH:mm:ss').format(DateTime.now());
                            final totalDur = SyncService.lastTotalSyncDuration;
                            final topSlow = SyncService.lastSyncTimings.entries
                                .toList()
                              ..sort((a, b) => b.value.compareTo(a.value));
                            final topText = topSlow
                                .take(3)
                                .map((e) =>
                                    '${e.key}=${e.value.inMilliseconds}ms')
                                .join(', ');
                            final durInfo = totalDur != null
                                ? ' (${totalDur.inMilliseconds}ms; terlama: $topText)'
                                : '';
                            ref.read(syncLogsProvider.notifier).addLog(
                                '$successStr: Sinkronisasi data sukses$durInfo.');
                            ref.invalidate(recapsProvider);
                            ref.invalidate(platformDistributionProvider);
                            ref.invalidate(syncStatusProvider);
                            ref.invalidate(accountBalancesProvider);
                            ref.invalidate(goalsProvider);
                            messenger.showSnackBar(
                              const SnackBar(
                                  content: Text('Sinkronisasi selesai dipicu')),
                            );
                          } catch (e) {
                            ref.invalidate(syncStatusProvider);
                            final failStr =
                                DateFormat('HH:mm:ss').format(DateTime.now());
                            ref
                                .read(syncLogsProvider.notifier)
                                .addLog('$failStr: Sinkronisasi gagal: $e');
                            messenger.showSnackBar(
                              SnackBar(content: Text('Sinkronisasi gagal: $e')),
                            );
                          }
                        },
                      ),
                    ],
                  ),
                  const Divider(height: 24),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Email Akun:',
                        style: TextStyle(color: Colors.black54, fontSize: 13),
                      ),
                      Expanded(
                        child: Text(
                          supabaseUser?.email ?? 'Tidak Terdeteksi',
                          textAlign: TextAlign.end,
                          style: const TextStyle(
                              fontWeight: FontWeight.bold, fontSize: 12),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ValueListenableBuilder<String?>(
                    valueListenable: SyncService.syncProgressNotifier,
                    builder: (context, progress, _) {
                      if (progress == null) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Row(
                          children: [
                            const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                progress,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF1D4ED8),
                                ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  _buildHonestSyncStatusCard(ref),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final confirm = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('Keluar Akun'),
                            content: const Text(
                                'Apakah Anda yakin ingin keluar dari akun Anda?'),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, false),
                                child: const Text('Batal'),
                              ),
                              TextButton(
                                onPressed: () => Navigator.pop(ctx, true),
                                child: const Text('Keluar',
                                    style: TextStyle(color: Colors.red)),
                              ),
                            ],
                          ),
                        );
                        if (confirm == true) {
                          await Supabase.instance.client.auth.signOut();

                          // Hapus pin keamanan lokal demi keamanan
                          await SecurityService.clearAllSecurity();

                          if (context.mounted) {
                            final messenger = ScaffoldMessenger.of(context);
                            Navigator.pushAndRemoveUntil(
                              context,
                              MaterialPageRoute(
                                  builder: (_) => const LoginScreen()),
                              (route) => false,
                            );
                            messenger.showSnackBar(
                              const SnackBar(
                                  content: Text('Anda telah keluar dari akun')),
                            );
                          }
                        }
                      },
                      icon: const Icon(Icons.logout, color: Colors.redAccent),
                      label: const Text('KELUAR DARI AKUN',
                          style: TextStyle(color: Colors.redAccent)),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Colors.redAccent),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        final confirm = await showDialog<bool>(
                          context: context,
                          builder: (ctx) => AlertDialog(
                            title: const Text('Kirim Ulang Data ke Cloud'),
                            content: const Text(
                              'Fitur ini akan menandai semua data lokal di perangkat ini (rekap harian, transaksi, rekening, motor, order) agar diunggah ulang ke Supabase Cloud.\n\nGunakan fitur ini jika data di cloud kosong atau belum sinkron.',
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
                                child: const Text('Kirim Ulang Sekarang'),
                              ),
                            ],
                          ),
                        );
                        if (confirm == true) {
                          final nowStr =
                              DateFormat('HH:mm:ss').format(DateTime.now());
                          ref.read(syncLogsProvider.notifier).addLog(
                              '$nowStr: Menandai seluruh data lokal untuk dikirim ulang...');
                          try {
                            await SyncService.markAllForReupload();
                            await SyncService.sync();
                            final successStr =
                                DateFormat('HH:mm:ss').format(DateTime.now());
                            ref.read(syncLogsProvider.notifier).addLog(
                                '$successStr: Seluruh data lokal berhasil dikirim ulang ke Supabase.');
                            ref.invalidate(recapsProvider);
                            ref.invalidate(platformDistributionProvider);
                            ref.invalidate(syncStatusProvider);
                            ref.invalidate(accountBalancesProvider);
                            ref.invalidate(goalsProvider);
                            messenger.showSnackBar(
                              const SnackBar(
                                content: Text(
                                    'Seluruh data lokal berhasil dikirim ulang ke Cloud'),
                                backgroundColor: Color(0xFF2E7D32),
                              ),
                            );
                          } catch (e) {
                            ref.invalidate(syncStatusProvider);
                            final failStr =
                                DateFormat('HH:mm:ss').format(DateTime.now());
                            ref.read(syncLogsProvider.notifier).addLog(
                                '$failStr: Gagal kirim ulang: $e');
                            messenger.showSnackBar(
                              SnackBar(
                                content: Text('Gagal kirim ulang data: $e'),
                                backgroundColor: Colors.redAccent,
                              ),
                            );
                          }
                        }
                      },
                      icon: const Icon(Icons.cloud_upload_outlined,
                          color: Color(0xFF2E7D32)),
                      label: const Text('KIRIM ULANG SEMUA DATA KE CLOUD',
                          style: TextStyle(
                              color: Color(0xFF2E7D32),
                              fontWeight: FontWeight.bold,
                              fontSize: 12)),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Color(0xFF2E7D32)),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        final messenger = ScaffoldMessenger.of(context);
                        final nowStr =
                            DateFormat('HH:mm:ss').format(DateTime.now());
                        ref.read(syncLogsProvider.notifier).addLog(
                            '$nowStr: Memulai tarik ulang penuh dari Supabase...');
                        try {
                          await SyncService.fullRepull();
                          final okStr =
                              DateFormat('HH:mm:ss').format(DateTime.now());
                          final totalDur = SyncService.lastTotalSyncDuration;
                          final durInfo = totalDur != null
                              ? ' (${totalDur.inMilliseconds}ms)'
                              : '';
                          ref.read(syncLogsProvider.notifier).addLog(
                              '$okStr: Tarik ulang penuh selesai$durInfo.');
                          ref.invalidate(recapsProvider);
                          ref.invalidate(platformDistributionProvider);
                          ref.invalidate(syncStatusProvider);
                          ref.invalidate(accountBalancesProvider);
                          ref.invalidate(goalsProvider);
                          messenger.showSnackBar(
                            const SnackBar(
                              content: Text('Tarik ulang penuh selesai'),
                              backgroundColor: Color(0xFF1D4ED8),
                            ),
                          );
                        } catch (e) {
                          ref.invalidate(syncStatusProvider);
                          messenger.showSnackBar(
                            SnackBar(
                              content: Text('Gagal tarik ulang penuh: $e'),
                              backgroundColor: Colors.redAccent,
                            ),
                          );
                        }
                      },
                      icon: const Icon(Icons.cloud_download_outlined,
                          color: Color(0xFF1D4ED8)),
                      label: const Text('TARIK ULANG PENUH DARI CLOUD',
                          style: TextStyle(
                              color: Color(0xFF1D4ED8),
                              fontWeight: FontWeight.bold,
                              fontSize: 12)),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Color(0xFF1D4ED8)),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Riwayat Log Sinkronisasi:',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    height: 120,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: ListView.builder(
                      itemCount: syncLogs.length,
                      itemBuilder: (context, idx) {
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2.0),
                          child: Text(
                            syncLogs[syncLogs.length -
                                1 -
                                idx], // logs terbaru di atas
                            style: TextStyle(
                                fontSize: 11,
                                color: Colors.grey.shade700,
                                fontFamily: 'monospace'),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          // ZONA BERBAHAYA
          Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(color: Colors.red.shade200),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.warning_amber_rounded, color: Colors.red.shade700),
                      const SizedBox(width: 8),
                      Text(
                        'Zona Berbahaya',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Colors.red.shade700,
                          fontSize: 16,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Reset data rekap kerja dan keuangan SF Daily. File cadangan akan otomatis diekspor sebelum penghapusan.',
                    style: TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.red,
                        side: const BorderSide(color: Colors.red),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      icon: const Icon(Icons.delete_forever),
                      label: const Text('RESET DATA REKAP & KEUANGAN'),
                      onPressed: () => _showResetSfDataDialog(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),
          const Center(
            child: Text(
              'Aplikasi Rekap Harian v1.0.0\n© 2026 D\'Azhars Studio',
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.black38, fontSize: 11),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }

  Widget _buildHonestSyncStatusCard(WidgetRef ref) {
    final syncStatusAsync = ref.watch(syncStatusProvider);
    final fmt = DateFormat('dd MMM yyyy HH:mm', 'id_ID');

    return syncStatusAsync.when(
      loading: () => const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: LinearProgressIndicator(),
      ),
      error: (e, _) => Text(
        'Gagal membaca status sinkronisasi: $e',
        style: const TextStyle(color: Colors.red, fontSize: 12),
      ),
      data: (status) {
        final Color bgColor = status.hasFailures
            ? const Color(0xFFFEF2F2)
            : (status.hasPending
                ? const Color(0xFFFFFBEB)
                : const Color(0xFFF0FDF4));
        final Color borderColor = status.hasFailures
            ? Colors.red.shade200
            : (status.hasPending
                ? Colors.amber.shade300
                : Colors.green.shade200);
        final Color titleColor = status.hasFailures
            ? Colors.red.shade800
            : (status.hasPending
                ? Colors.amber.shade900
                : const Color(0xFF166534));
        final String headline = status.hasFailures
            ? 'Ada ${status.failures.length} baris gagal terkirim'
            : (status.hasPending
                ? '${status.totalPending + status.pendingDeletions} perubahan belum terkirim'
                : 'Semua data lokal tersinkron');

        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: bgColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    status.hasFailures
                        ? Icons.error_outline
                        : (status.hasPending
                            ? Icons.sync_problem_outlined
                            : Icons.check_circle_outline),
                    size: 18,
                    color: titleColor,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      headline,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: titleColor,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                'Sinkron sukses terakhir: ${status.lastSuccessAt != null ? fmt.format(status.lastSuccessAt!) : "Belum tercatat"}',
                style: TextStyle(fontSize: 11, color: Colors.grey.shade700),
              ),
              if (status.pendingByTable.isNotEmpty ||
                  status.pendingDeletions > 0) ...[
                const SizedBox(height: 8),
                const Text(
                  'Belum terkirim per tabel:',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 11),
                ),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    ...status.pendingByTable.entries.map(
                      (e) => Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.grey.shade300),
                        ),
                        child: Text(
                          '${e.key}: ${e.value}',
                          style: const TextStyle(
                              fontSize: 11, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                    if (status.pendingDeletions > 0)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.grey.shade300),
                        ),
                        child: Text(
                          'antrean hapus: ${status.pendingDeletions}',
                          style: const TextStyle(
                              fontSize: 11, fontWeight: FontWeight.w600),
                        ),
                      ),
                  ],
                ),
              ],
              if (status.failures.isNotEmpty) ...[
                const SizedBox(height: 10),
                Text(
                  'Daftar Baris Gagal (${status.failures.length}):',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 11,
                    color: Colors.red.shade900,
                  ),
                ),
                const SizedBox(height: 4),
                ...status.failures.take(10).map(
                      (f) => Container(
                        margin: const EdgeInsets.only(bottom: 6),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: Colors.red.shade200),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${f.tableName} • ${f.recordId} (coba: ${f.attempts}x)',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 11,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              f.errorMessage,
                              style: TextStyle(
                                fontSize: 11,
                                color: Colors.red.shade800,
                                fontFamily: 'monospace',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                if (status.failures.any((f) =>
                    const {'petty_cash_item', 'daily_order', 'daily_extra'}
                        .contains(f.tableName) &&
                    (f.errorCode == '23503' ||
                        f.errorMessage.contains('Induk rekap'))))
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: OutlinedButton.icon(
                      onPressed: _cleanupOrphanRecapChildrenWithBackup,
                      icon: const Icon(Icons.cleaning_services_outlined,
                          size: 16),
                      label: const Text('Bersihkan data yatim (buat backup dulu)'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.red.shade800,
                        side: BorderSide(color: Colors.red.shade300),
                      ),
                    ),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }

  Future<void> _cleanupOrphanRecapChildrenWithBackup() async {
    String? persistentPath;
    try {
      final jsonStr = await BackupService.exportLocalBackupJson();
      final timestamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
      final docsDir = await getApplicationDocumentsDirectory();
      final filePath =
          p.join(docsDir.path, 'backup_sebelum_bersih_yatim_$timestamp.json');
      final file = File(filePath);
      await file.writeAsString(jsonStr);
      if (await file.exists()) {
        persistentPath = filePath;
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Backup gagal, pembersihan dibatalkan: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
      return;
    }

    if (persistentPath == null || !mounted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Backup gagal, pembersihan dibatalkan.'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Bersihkan Data Yatim?'),
        content: Text(
          'Cadangan JSON lokal sudah tersimpan di:\n$persistentPath\n\n'
          'Baris anak rekap (petty_cash_item / daily_order / daily_extra) yang induk daily_recap-nya tidak ditemukan di lokal maupun server akan dihapus dari perangkat ini. Lanjutkan?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('Ya, Bersihkan',
                style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    try {
      final removed = await SyncService.cleanupOrphanRecapChildren();
      ref.invalidate(syncStatusProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '$removed baris yatim dibersihkan. Cadangan: $persistentPath',
            ),
            backgroundColor: const Color(0xFF2E7D32),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Pembersihan dibatalkan (gagal cek server): $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  Future<bool> _exportLocalBackupJson() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final jsonStr = await BackupService.exportLocalBackupJson();
      final timestamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
      final tempDir = await getTemporaryDirectory();
      final filePath = p.join(tempDir.path, 'sf_daily_backup_$timestamp.json');
      final file = File(filePath);
      await file.writeAsString(jsonStr);
      if (!await file.exists()) return false;

      await Share.shareXFiles(
        [
          XFile(
            filePath,
            mimeType: 'application/json',
            name: 'sf_daily_backup_$timestamp.json',
          ),
        ],
        subject: 'Cadangan JSON Lokal SF Daily ($timestamp)',
        text: 'Cadangan lengkap seluruh tabel lokal SF Daily dalam format JSON.',
      );

      if (mounted) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('Cadangan JSON lokal berhasil dibuat dan siap disimpan'),
            backgroundColor: Color(0xFF2E7D32),
          ),
        );
      }
      return true;
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text('Gagal mengekspor cadangan JSON: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
      return false;
    }
  }

  Future<void> _backupDatabase() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final dbPath = await getDatabasesPath();
      final originalFile = File(p.join(dbPath, 'sf_daily_recap.db'));
      if (!await originalFile.exists()) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text(
                'File database sf_daily_recap.db belum ditemukan di perangkat'),
            backgroundColor: Colors.redAccent,
          ),
        );
        return;
      }

      final timestamp = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
      final tempDir = await getTemporaryDirectory();
      final backupPath =
          p.join(tempDir.path, 'sf_daily_recap_backup_$timestamp.db');
      await originalFile.copy(backupPath);

      await Share.shareXFiles(
        [
          XFile(backupPath,
              mimeType: 'application/x-sqlite3',
              name: 'sf_daily_recap_$timestamp.db')
        ],
        subject: 'Cadangan Database SF Daily Recap ($timestamp)',
        text: 'File cadangan database lokal SF Daily Recap (sf_daily_recap.db)',
      );

      if (mounted) {
        messenger.showSnackBar(
          const SnackBar(
            content: Text('File cadangan database siap dibagikan/disimpan'),
            backgroundColor: Color(0xFF2E7D32),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text('Gagal mencadangkan database: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  Future<void> _exportMonthlyTransactionsCsv() async {
    DateTime selectedMonth =
        DateTime(DateTime.now().year, DateTime.now().month, 1);

    await showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final monthFormat = DateFormat('MMMM yyyy', 'id_ID');
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      const Icon(Icons.table_chart_outlined,
                          color: Color(0xFF2E7D32)),
                      const SizedBox(width: 10),
                      Text(
                        'Ekspor CSV Transaksi',
                        style:
                            Theme.of(context).textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: const Color(0xFF0F172A),
                                ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Pilih bulan transaksi yang ingin diekspor ke file CSV:',
                    style: TextStyle(fontSize: 13, color: Colors.black54),
                  ),
                  const SizedBox(height: 16),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade50,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.grey.shade300),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        IconButton(
                          icon: const Icon(Icons.chevron_left),
                          onPressed: () {
                            setSheetState(() {
                              selectedMonth = DateTime(
                                selectedMonth.year,
                                selectedMonth.month - 1,
                                1,
                              );
                            });
                          },
                        ),
                        Text(
                          monthFormat.format(selectedMonth),
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.chevron_right),
                          onPressed: () {
                            setSheetState(() {
                              selectedMonth = DateTime(
                                selectedMonth.year,
                                selectedMonth.month + 1,
                                1,
                              );
                            });
                          },
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 24),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await _generateAndShareCsv(selectedMonth);
                      },
                      icon: const Icon(Icons.download, color: Colors.white),
                      label: const Text(
                        'EKSPOR & BAGIKAN CSV',
                        style: TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF2E7D32),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _generateAndShareCsv(DateTime month) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final ledgerService = ref.read(ledgerServiceProvider);
      final startDate = DateTime(month.year, month.month, 1);
      final endDate = DateTime(month.year, month.month + 1, 0);

      final txs = await ledgerService.getTransactions(
        startDate: startDate,
        endDate: endDate,
      );

      if (txs.isEmpty) {
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              'Tidak ada transaksi pada ${DateFormat("MMMM yyyy", "id_ID").format(month)}',
            ),
            backgroundColor: Colors.orange,
          ),
        );
        return;
      }

      final accounts = await ledgerService.getAccounts();
      final accountsMap = {for (var a in accounts) a.id: a.name};

      final buffer = StringBuffer();
      // CSV Header (tanpa kolom pool kas sesuai Tahap 1 Poin H)
      buffer.writeln(
        'Tanggal,Jenis,Nominal,Rekening Sumber,Rekening Tujuan,Aktivitas,Kategori,Status,Catatan',
      );

      for (final tx in txs) {
        final dateStr = tx.tanggal.toIso8601String().split('T').first;
        final kindStr = tx.kind == 'income'
            ? 'Pemasukan'
            : (tx.kind == 'expense' ? 'Pengeluaran' : 'Transfer');
        final amountStr = tx.amount.toString();
        final fromAcc = _escapeCsv(accountsMap[tx.accountId] ?? tx.accountId);
        final toAcc = tx.toAccountId != null
            ? _escapeCsv(accountsMap[tx.toAccountId] ?? tx.toAccountId!)
            : '';
        final activityStr = tx.activity;
        final categoryStr = _escapeCsv(tx.category ?? '');
        final statusStr = tx.status == 'cleared' ? 'Cair' : 'Pending';
        final noteStr = _escapeCsv(tx.note ?? '');

        buffer.writeln(
          '$dateStr,$kindStr,$amountStr,$fromAcc,$toAcc,$activityStr,$categoryStr,$statusStr,$noteStr',
        );
      }

      final tempDir = await getTemporaryDirectory();
      final monthLabel = DateFormat('yyyy_MM').format(month);
      final csvPath = p.join(tempDir.path, 'transaksi_sf_$monthLabel.csv');
      final csvFile = File(csvPath);
      await csvFile.writeAsString(buffer.toString());

      await Share.shareXFiles(
        [
          XFile(csvPath,
              mimeType: 'text/csv', name: 'transaksi_sf_$monthLabel.csv')
        ],
        subject:
            'Ekspor Transaksi SF Daily Recap (${DateFormat("MMMM yyyy", "id_ID").format(month)})',
        text:
            'File CSV Transaksi Keuangan SF Daily Recap bulan ${DateFormat("MMMM yyyy", "id_ID").format(month)}',
      );

      if (mounted) {
        messenger.showSnackBar(
          const SnackBar(
            content:
                Text('File CSV berhasil dibuat dan siap dibagikan/disimpan'),
            backgroundColor: Color(0xFF2E7D32),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        messenger.showSnackBar(
          SnackBar(
            content: Text('Gagal mengekspor CSV: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    }
  }

  void _showResetSfDataDialog(BuildContext context) {
    showModalBottomSheet(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.warning_amber_rounded, color: Colors.red, size: 28),
                    SizedBox(width: 8),
                    Text(
                      'Pilih Jenis Reset Data',
                      style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: Colors.red),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                const Text(
                  'Cadangan database SQLite akan otomatis dibuat dan dibagikan sebelum data dihapus. Akun Supabase dan PIN aplikasi tetap aman dipertahankan.',
                  style: TextStyle(fontSize: 13, color: Colors.black87),
                ),
                const SizedBox(height: 20),
                ListTile(
                  tileColor: Colors.grey.withOpacity(0.08),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  leading: const Icon(Icons.phone_android, color: Colors.orange),
                  title: const Text('1. Hapus Data di Perangkat Saja', style: TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: const Text('Kosongkan data lokal HP. Data server tetap ada.'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _proceedSfResetFlow(isServerIncluded: false);
                  },
                ),
                const SizedBox(height: 12),
                ListTile(
                  tileColor: Colors.red.withOpacity(0.08),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  leading: const Icon(Icons.cloud_off, color: Colors.red),
                  title: const Text('2. Hapus Semua Data (Perangkat & Server)', style: TextStyle(fontWeight: FontWeight.bold, color: Colors.red)),
                  subtitle: const Text('Reset total rekap dan transaksi di HP dan Supabase Cloud.'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _proceedSfResetFlow(isServerIncluded: true);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _proceedSfResetFlow({required bool isServerIncluded}) async {
    // 1. Ekspor cadangan database dulu
    await _backupDatabase();

    // 2. Cek PIN jika aktif
    final prefs = await SharedPreferences.getInstance();
    final isPinEnabled = prefs.getBool('pin_lock_enabled') ?? false;
    final hasPin = prefs.getString('app_pin') != null;

    if (isPinEnabled && hasPin) {
      if (!mounted) return;
      final pinResult = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => const PinLockScreen(mode: PinMode.normalLock),
        ),
      );
      if (pinResult != true) return;
    }

    if (!mounted) return;

    // 3. Konfirmasi teks HAPUS
    final confirmController = TextEditingController();
    final bool? confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('Konfirmasi Reset', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isServerIncluded
                    ? 'PERINGATAN: Semua rekap dan transaksi SF Daily di HP dan Server Cloud akan DIHAPUS PERMANEN.'
                    : 'Semua rekap dan transaksi di perangkat ini akan DIHAPUS.',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              const Text('Ketik kata "HAPUS" dengan huruf kapital di bawah untuk melanjutkan:'),
              const SizedBox(height: 10),
              TextField(
                controller: confirmController,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  hintText: 'HAPUS',
                ),
                onChanged: (_) => setDlgState(() {}),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: confirmController.text.trim() == 'HAPUS'
                  ? () => Navigator.pop(ctx, true)
                  : null,
              child: const Text('HAPUS DATA SEKARANG'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true) return;

    // 4. Eksekusi
    try {
      if (isServerIncluded) {
        final client = Supabase.instance.client;
        if (client.auth.currentUser != null) {
          final uid = client.auth.currentUser!.id;
          final serverTables = [
            'daily_order',
            'petty_cash_item',
            'daily_extra',
            'daily_recap',
            'transactions',
            'fuel_fillings',
            'vehicle_logs',
            'service_items',
            'vehicles',
            'accounts',
            'task_subitems',
            'task_completions',
            'tasks',
          ];
          for (final t in serverTables) {
            try {
              await client.from(t).delete().eq('user_id', uid);
            } catch (err) {
              debugPrint('Server reset $t dilewati: $err');
            }
          }
        }
      }

      final db = await LocalDb.instance.database;
      await db.transaction((txn) async {
        final tables = [
          'daily_order',
          'petty_cash_item',
          'daily_extra',
          'daily_recap',
          'transactions',
          'fuel_fillings',
          'vehicle_logs',
          'service_items',
          'vehicles',
          'accounts',
          'task_subitems',
          'task_completions',
          'tasks',
          'pending_deletions',
        ];
        for (final table in tables) {
          try {
            await txn.delete(table);
          } catch (e) {
            debugPrint('Reset lokal $table dilewati: $e');
          }
        }
      });

      ref.invalidate(recapsProvider);
      ref.invalidate(accountsProvider);
      ref.invalidate(accountBalancesProvider);
      ref.invalidate(vehiclesProvider);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isServerIncluded
                ? 'Semua data SF Daily di HP & Server berhasil direset bersih.'
                : 'Data lokal SF Daily berhasil direset.'),
            backgroundColor: const Color(0xFF2E7D32),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal mereset data: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  String _escapeCsv(String value) {
    if (value.contains(',') || value.contains('"') || value.contains('\n')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }
}
