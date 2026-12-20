import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../logic/ledger_math.dart';
import '../../models/account.dart';
import '../../models/ledger_transaction.dart';
import '../../models/wallet_keys.dart';
import '../../providers/finance_providers.dart';

class TransactionFormSheet extends ConsumerStatefulWidget {
  final LedgerTransaction? existingTransaction;
  final String? initialKind;
  final String? initialActivity;

  const TransactionFormSheet({
    super.key,
    this.existingTransaction,
    this.initialKind,
    this.initialActivity,
  });

  @override
  ConsumerState<TransactionFormSheet> createState() =>
      _TransactionFormSheetState();
}

class _TransactionFormSheetState extends ConsumerState<TransactionFormSheet> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _noteController = TextEditingController();

  late String _kind; // income, expense, transfer
  late DateTime _tanggal;
  String? _accountId;
  String? _toAccountId;
  String? _selectedCategory;
  String? _selectedGroup;
  String? _vehicleId;
  bool _isPending = false;
  bool _isLoading = false;
  bool _userPickedAccountManually = false;

  @override
  void initState() {
    super.initState();
    final tx = widget.existingTransaction;
    if (tx != null) {
      _kind = tx.kind;
      _tanggal = tx.tanggal;
      _amountController.text = tx.amount.toString();
      _accountId = tx.accountId;
      _toAccountId = tx.toAccountId;
      _selectedCategory = tx.kind == 'transfer' ? null : tx.category;
      _vehicleId = tx.vehicleId;
      _noteController.text = tx.note ?? '';
      _isPending = tx.status == 'pending';
      _userPickedAccountManually = true;
    } else {
      _kind = widget.initialKind ?? 'income';
      _tanggal = DateTime.now();
      if (_kind == 'income') {
        _selectedCategory = widget.initialActivity == 'ojol'
            ? 'Ojol ShopeeFood'
            : 'Gaji pokok';
        _selectedGroup = CategoryGroups.pemasukanKerja;
      } else if (_kind == 'expense') {
        _selectedCategory = widget.initialActivity == 'kendaraan'
            ? 'BBM'
            : 'Makan';
        _selectedGroup = widget.initialActivity == 'kendaraan'
            ? CategoryGroups.biayaKendaraan
            : CategoryGroups.pribadi;
      }
      _loadLastPreferences();
    }
  }

  Future<void> _loadLastPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      _accountId ??= prefs.getString('last_ledger_account_id');
      _vehicleId ??= prefs.getString('last_ledger_vehicle_id');
    });
  }

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  String _resolvedActivity(Map<String, List<String>> allCategories) {
    if (_kind == 'transfer') return 'pribadi';
    final catService = ref.read(categoryServiceProvider);
    final group = _selectedGroup ??
        catService.findGroupForCategory(_selectedCategory, allCategories);
    return activityForCategoryGroup(
      kind: _kind,
      group: group,
      category: _selectedCategory,
    );
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _tanggal,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 365)),
      builder: (context, child) {
        return Theme(
          data: Theme.of(context).copyWith(
            colorScheme: const ColorScheme.light(
              primary: Color(0xFF2E7D32),
              onPrimary: Colors.white,
              surface: Colors.white,
              onSurface: Color(0xFF0F172A),
            ),
          ),
          child: child!,
        );
      },
    );
    if (picked != null) {
      setState(() => _tanggal = picked);
    }
  }

  Future<void> _showAddCustomCategoryDialog() async {
    final allowedGroups = CategoryGroups.groupsForKind(_kind);
    if (allowedGroups.isEmpty) return;

    String chosenGroup =
        allowedGroups.contains(_selectedGroup) ? _selectedGroup! : allowedGroups.first;
    final nameCtrl = TextEditingController();

    final created = await showDialog<({String group, String name})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Tambah Kategori Baru'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: chosenGroup,
                decoration: InputDecoration(
                  labelText: 'Kelompok',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                items: allowedGroups
                    .map((g) => DropdownMenuItem(value: g, child: Text(g)))
                    .toList(),
                onChanged: (val) {
                  if (val != null) setDialogState(() => chosenGroup = val);
                },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: nameCtrl,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: 'Nama Kategori',
                  hintText: 'Misal: Bonus target / Cuci motor',
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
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
              onPressed: () {
                final text = nameCtrl.text.trim();
                if (text.isEmpty) return;
                Navigator.pop(ctx, (group: chosenGroup, name: text));
              },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2E7D32),
                foregroundColor: Colors.white,
              ),
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );

    nameCtrl.dispose();
    if (created == null) return;

    await ref.read(categoryServiceProvider).addCustomCategory(
          group: created.group,
          name: created.name,
        );
    ref.invalidate(allCategoriesByGroupProvider);
    if (!mounted) return;
    setState(() {
      _selectedGroup = created.group;
      _selectedCategory = created.name;
    });
  }

  void _maybeSuggestWalletForCategory(
    String? category,
    List<Account> activeAccounts,
  ) {
    if (_userPickedAccountManually || widget.existingTransaction != null) return;
    if (category == null) return;
    final lower = category.trim().toLowerCase();
    if (lower == 'ojol shopeefood') {
      final sf = activeAccounts.where((a) => a.walletKey == WalletKeys.shopeefood);
      if (sf.isNotEmpty) {
        _accountId = sf.first.id;
      }
    }
  }

  Future<void> _saveTransaction(Map<String, List<String>> allCategories) async {
    if (!_formKey.currentState!.validate()) return;

    final rawAmount = int.tryParse(_amountController.text.replaceAll('.', ''));
    if (rawAmount == null || rawAmount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Nominal harus berupa angka bulat positif.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (_accountId == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pilih rekening sumber.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    if (_kind == 'transfer') {
      if (_toAccountId == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Pilih rekening tujuan transfer.'),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }
      if (_accountId == _toAccountId) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Rekening tujuan tidak boleh sama dengan sumber.'),
            backgroundColor: Colors.red,
          ),
        );
        return;
      }
    } else if (_selectedCategory == null || _selectedCategory!.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Pilih kategori transaksi terlebih dahulu.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    // Poin Z: Saran jika memilih Pengeluaran dengan kategori Biaya investasi
    if (_kind == 'expense' && _selectedCategory == kInvestmentExpenseCategory) {
      final proceedAsExpense = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Top Up Investasi?'),
          content: const Text(
            'Jika ini pembelian / top up investasi, gunakan tombol "Beli / Top Up" di halaman Investasi agar modal dan saldo dompet tercatat benar.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Lanjut sebagai Biaya'),
            ),
          ],
        ),
      );
      if (proceedAsExpense != true) return;
    }

    // Poin U: Peringatan jika tanggal transaksi sebelum opening_date rekening/aset
    final ledgerServicePre = ref.read(ledgerServiceProvider);
    final allAccounts = await ledgerServicePre.getAccounts(activeOnly: false);
    final checkIds = <String>[
      _accountId!,
      if (_kind == 'transfer' && _toAccountId != null) _toAccountId!,
    ];
    for (final accId in checkIds) {
      final idx = allAccounts.indexWhere((a) => a.id == accId);
      if (idx == -1) continue;
      final acc = allAccounts[idx];
      if (isDateBeforeOpeningDate(_tanggal, acc.openingDate)) {
        if (!mounted) return;
        final openStr = DateFormat('d MMM yyyy', 'id_ID').format(acc.openingDate!);
        final txStr = DateFormat('d MMM yyyy', 'id_ID').format(_tanggal);
        final action = await showDialog<String>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('Tanggal Sebelum Saldo Awal'),
            content: Text(
              'Tanggal transaksi ($txStr) lebih awal dari saldo awal ${acc.name} ($openStr). '
              'Transaksi ini tidak akan masuk ke saldo rekening tersebut.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, 'cancel'),
                child: const Text('Batal'),
              ),
              if (!acc.isOpeningLocked)
                TextButton(
                  onPressed: () => Navigator.pop(ctx, 'move_opening'),
                  child: const Text('Mundurkan Saldo Awal'),
                ),
              ElevatedButton(
                onPressed: () => Navigator.pop(ctx, 'proceed'),
                child: const Text('Tetap Simpan'),
              ),
            ],
          ),
        );
        if (action == null || action == 'cancel') return;
        if (action == 'move_opening') {
          await ledgerServicePre.saveAccount(
            acc.copyWith(
              openingDate: DateTime(_tanggal.year, _tanggal.month, _tanggal.day),
              updatedAt: DateTime.now(),
              isSynced: 0,
            ),
          );
        }
      }
    }

    setState(() => _isLoading = true);

    try {
      final ledgerService = ref.read(ledgerServiceProvider);
      final derivedActivity = _resolvedActivity(allCategories);
      final isVehicleCost = _kind == 'expense' && derivedActivity == 'kendaraan';
      final finalCategory = _kind == 'transfer'
          ? null
          : (_selectedCategory?.trim().isEmpty == true
              ? null
              : _selectedCategory!.trim());

      final tx = widget.existingTransaction != null
          ? widget.existingTransaction!.copyWith(
              tanggal: _tanggal,
              kind: _kind,
              amount: rawAmount,
              accountId: _accountId!,
              toAccountId: _kind == 'transfer' ? _toAccountId : null,
              pool: 'utama',
              toPool: _kind == 'transfer' ? 'utama' : null,
              activity: _kind == 'transfer' ? 'pribadi' : derivedActivity,
              category: finalCategory,
              vehicleId: isVehicleCost ? _vehicleId : null,
              status: (_kind == 'income' && _isPending) ? 'pending' : 'cleared',
              note: _noteController.text.trim().isEmpty
                  ? null
                  : _noteController.text.trim(),
            )
          : LedgerTransaction.create(
              tanggal: _tanggal,
              kind: _kind,
              amount: rawAmount,
              accountId: _accountId!,
              toAccountId: _kind == 'transfer' ? _toAccountId : null,
              pool: 'utama',
              toPool: _kind == 'transfer' ? 'utama' : null,
              activity: _kind == 'transfer' ? 'pribadi' : derivedActivity,
              category: finalCategory,
              vehicleId: isVehicleCost ? _vehicleId : null,
              status: (_kind == 'income' && _isPending) ? 'pending' : 'cleared',
              note: _noteController.text.trim().isEmpty
                  ? null
                  : _noteController.text.trim(),
            );

      if (widget.existingTransaction != null) {
        await ledgerService.updateTransaction(tx);
      } else {
        await ledgerService.addTransaction(tx);
      }

      // Simpan preferensi terakhir
      final prefs = await SharedPreferences.getInstance();
      if (_accountId != null) {
        await prefs.setString('last_ledger_account_id', _accountId!);
      }
      if (_vehicleId != null) {
        await prefs.setString('last_ledger_vehicle_id', _vehicleId!);
      }

      // Segarkan provider terkait
      ref.invalidate(accountBalancesProvider);
      ref.invalidate(cashWalletSnapshotProvider);
      ref.invalidate(dashboardLedgerProvider);
      ref.invalidate(monthSummaryProvider);
      ref.invalidate(transactionsProvider);
      ref.invalidate(goalsProvider);
      ref.invalidate(syncStatusProvider);

      if (mounted) {
        Navigator.pop(context, true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(widget.existingTransaction != null
                ? 'Transaksi berhasil diperbarui'
                : 'Transaksi berhasil disimpan'),
            backgroundColor: const Color(0xFF2E7D32),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal menyimpan transaksi: $e'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  List<DropdownMenuItem<String>> _buildGroupedCategoryItems(
    Map<String, List<String>> allCategories,
  ) {
    final allowedGroups = CategoryGroups.groupsForKind(_kind);
    final items = <DropdownMenuItem<String>>[];
    final addedLower = <String>{};

    for (final group in allowedGroups) {
      items.add(
        DropdownMenuItem<String>(
          value: '__header__$group',
          enabled: false,
          child: Text(
            group.toUpperCase(),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: Colors.blueGrey.shade600,
              letterSpacing: 0.5,
            ),
          ),
        ),
      );
      final cats = allCategories[group] ?? const <String>[];
      for (final cat in cats) {
        final lower = cat.toLowerCase();
        if (addedLower.add(lower)) {
          items.add(
            DropdownMenuItem<String>(
              value: cat,
              child: Padding(
                padding: const EdgeInsets.only(left: 10),
                child: Text(cat),
              ),
            ),
          );
        }
      }
    }

    // Jika sedang edit transaksi lama dengan kategori yang belum ada di daftar
    if (_selectedCategory != null &&
        _selectedCategory!.trim().isNotEmpty &&
        !addedLower.contains(_selectedCategory!.trim().toLowerCase())) {
      items.add(
        DropdownMenuItem<String>(
          value: _selectedCategory,
          child: Padding(
            padding: const EdgeInsets.only(left: 10),
            child: Text(_selectedCategory!),
          ),
        ),
      );
    }

    return items;
  }

  @override
  Widget build(BuildContext context) {
    final accountsAsync = ref.watch(accountsProvider);
    final vehiclesAsync = ref.watch(vehiclesProvider);
    final categoriesAsync = ref.watch(allCategoriesByGroupProvider);
    final allCategories = categoriesAsync.value ?? CategoryGroups.defaultCategories;
    final activeAccountsList =
        (accountsAsync.value ?? <Account>[]).where((a) => a.isActive).toList();

    final isEdit = widget.existingTransaction != null;
    final derivedActivity = _resolvedActivity(allCategories);
    final showVehiclePicker =
        _kind == 'expense' && derivedActivity == 'kendaraan';

    // Pastikan nilai dropdown kategori valid untuk kind saat ini
    final groupedItems = _buildGroupedCategoryItems(allCategories);
    final selectableValues = groupedItems
        .where((i) => i.enabled && i.value != null)
        .map((i) => i.value!)
        .toSet();
    final effectiveCategory =
        (_selectedCategory != null && selectableValues.contains(_selectedCategory))
            ? _selectedCategory
            : null;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
        left: 20,
        right: 20,
        top: 20,
      ),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Handle bar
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

              // Title
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    isEdit ? 'Ubah Transaksi' : 'Catat Transaksi',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Segmented Button Kind
              Center(
                child: SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: 'income',
                      label: Text('Pemasukan'),
                      icon: Icon(Icons.arrow_downward, color: Colors.green),
                    ),
                    ButtonSegment(
                      value: 'expense',
                      label: Text('Pengeluaran'),
                      icon: Icon(Icons.arrow_upward, color: Colors.red),
                    ),
                    ButtonSegment(
                      value: 'transfer',
                      label: Text('Transfer'),
                      icon: Icon(Icons.swap_horiz, color: Colors.blue),
                    ),
                  ],
                  selected: {_kind},
                  onSelectionChanged: (val) {
                    setState(() {
                      _kind = val.first;
                      if (_kind == 'transfer') {
                        _selectedCategory = null;
                        _selectedGroup = null;
                        _isPending = false;
                      } else if (_kind == 'income') {
                        _selectedCategory = 'Gaji pokok';
                        _selectedGroup = CategoryGroups.pemasukanKerja;
                      } else if (_kind == 'expense') {
                        _selectedCategory = 'BBM';
                        _selectedGroup = CategoryGroups.biayaKendaraan;
                        _isPending = false;
                      }
                    });
                  },
                ),
              ),
              const SizedBox(height: 20),

              // Tanggal & Nominal
              Row(
                children: [
                  Expanded(
                    flex: 4,
                    child: InkWell(
                      onTap: _pickDate,
                      borderRadius: BorderRadius.circular(12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 14),
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.grey.shade400),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              DateFormat('d MMM yyyy', 'id_ID')
                                  .format(_tanggal),
                              style:
                                  const TextStyle(fontWeight: FontWeight.w600),
                            ),
                            const Icon(Icons.calendar_today,
                                size: 18, color: Color(0xFF2E7D32)),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 6,
                    child: TextFormField(
                      controller: _amountController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      decoration: InputDecoration(
                        labelText: 'Nominal (Rp)',
                        prefixText: 'Rp ',
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) {
                          return 'Wajib diisi';
                        }
                        final n = int.tryParse(val.replaceAll('.', ''));
                        if (n == null || n <= 0) {
                          return 'Nominal > 0';
                        }
                        return null;
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Jika Bukan Transfer -> Kategori Berkelompok + Tambah Kategori
              if (_kind != 'transfer') ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: effectiveCategory,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: 'Kategori',
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12)),
                        ),
                        items: groupedItems,
                        onChanged: (val) {
                          if (val == null || val.startsWith('__header__')) {
                            return;
                          }
                          final group = ref
                              .read(categoryServiceProvider)
                              .findGroupForCategory(val, allCategories);
                          setState(() {
                            _selectedCategory = val;
                            _selectedGroup = group;
                            _maybeSuggestWalletForCategory(
                                val, activeAccountsList);
                          });
                        },
                        validator: (val) => (val == null ||
                                val.trim().isEmpty ||
                                val.startsWith('__header__'))
                            ? 'Pilih kategori'
                            : null,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Tooltip(
                      message: 'Tambah kategori kustom',
                      child: SizedBox(
                        height: 56,
                        child: OutlinedButton(
                          onPressed: _showAddCustomCategoryDialog,
                          style: OutlinedButton.styleFrom(
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                          ),
                          child: const Icon(Icons.add, size: 20),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
              ],

              // Rekening Sumber
              accountsAsync.when(
                loading: () => const LinearProgressIndicator(),
                error: (e, _) => Text('Gagal memuat rekening: $e'),
                data: (accounts) {
                  // Poin Z: Form Transfer manual hanya untuk dompet likuid (bukan aset/investasi)
                  final activeAccounts = accounts
                      .where((a) =>
                          a.isActive &&
                          (_kind != 'transfer' || !a.isAssetOrInvestment))
                      .toList();
                  if (activeAccounts.isNotEmpty &&
                      (_accountId == null ||
                          !activeAccounts.any((a) => a.id == _accountId))) {
                    _accountId = activeAccounts.first.id;
                  }
                  return DropdownButtonFormField<String>(
                    value: activeAccounts.any((a) => a.id == _accountId)
                        ? _accountId
                        : null,
                    decoration: InputDecoration(
                      labelText: _kind == 'transfer'
                          ? 'Dari Rekening'
                          : (_kind == 'income' ? 'Masuk ke Dompet' : 'Bayar dari Dompet'),
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    items: activeAccounts.map((a) {
                      return DropdownMenuItem(
                        value: a.id,
                        child: Text('${a.name} (${a.kindText})'),
                      );
                    }).toList(),
                    onChanged: (val) => setState(() {
                      _accountId = val;
                      _userPickedAccountManually = true;
                    }),
                    validator: (val) =>
                        val == null ? 'Pilih rekening' : null,
                  );
                },
              ),
              const SizedBox(height: 16),

              // Jika Transfer -> Rekening Tujuan (tanpa kategori/aktivitas)
              if (_kind == 'transfer') ...[
                accountsAsync.when(
                  loading: () => const SizedBox(),
                  error: (_, __) => const SizedBox(),
                  data: (accounts) {
                    final activeAccounts = accounts
                        .where((a) => a.isActive && !a.isAssetOrInvestment)
                        .toList();
                    if (activeAccounts.isNotEmpty &&
                        (_toAccountId == null ||
                            !activeAccounts.any((a) => a.id == _toAccountId))) {
                      _toAccountId = activeAccounts.first.id;
                    }
                    return DropdownButtonFormField<String>(
                      value: activeAccounts.any((a) => a.id == _toAccountId)
                          ? _toAccountId
                          : null,
                      decoration: InputDecoration(
                        labelText: 'Ke Rekening',
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      items: activeAccounts.map((a) {
                        return DropdownMenuItem(
                          value: a.id,
                          child: Text('${a.name} (${a.kindText})'),
                        );
                      }).toList(),
                      onChanged: (val) => setState(() => _toAccountId = val),
                      validator: (val) => val == null ? 'Pilih tujuan' : null,
                    );
                  },
                ),
                const SizedBox(height: 16),
              ],

              // Jika kategori Biaya Kendaraan -> Pilih Motor
              if (showVehiclePicker) ...[
                vehiclesAsync.when(
                  loading: () => const LinearProgressIndicator(),
                  error: (e, _) => Text('Gagal memuat motor: $e'),
                  data: (vehicles) {
                    final activeVehicles =
                        vehicles.where((v) => v.isActive).toList();
                    if (activeVehicles.isNotEmpty && _vehicleId == null) {
                      _vehicleId = activeVehicles.first.id;
                    }
                    return DropdownButtonFormField<String>(
                      value: activeVehicles.any((v) => v.id == _vehicleId)
                          ? _vehicleId
                          : null,
                      decoration: InputDecoration(
                        labelText: 'Motor Terkait',
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12)),
                        helperText:
                            'Dicatat sebagai biaya kendaraan (mengurangi Hasil Kerja)',
                      ),
                      items: activeVehicles.map((v) {
                        return DropdownMenuItem(
                          value: v.id,
                          child: Text(v.name +
                              (v.plateHint != null ? ' (${v.plateHint})' : '')),
                        );
                      }).toList(),
                      onChanged: (val) => setState(() => _vehicleId = val),
                    );
                  },
                ),
                const SizedBox(height: 16),
              ],

              // Switch Belum Cair (Hanya Pemasukan)
              if (_kind == 'income') ...[
                Container(
                  decoration: BoxDecoration(
                    color: _isPending
                        ? Colors.amber.shade50
                        : Colors.grey.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: _isPending
                          ? Colors.amber.shade400
                          : Colors.grey.shade300,
                    ),
                  ),
                  child: SwitchListTile(
                    title: const Text(
                      'Komisi Belum Cair (Pending)',
                      style:
                          TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                    ),
                    subtitle: Text(
                      _isPending
                          ? 'Tidak masuk saldo rekening hingga ditandai cair.'
                          : 'Langsung masuk saldo rekening (cleared).',
                      style:
                          TextStyle(fontSize: 12, color: Colors.grey.shade700),
                    ),
                    value: _isPending,
                    activeColor: Colors.amber.shade800,
                    onChanged: (val) => setState(() => _isPending = val),
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // Catatan
              TextFormField(
                controller: _noteController,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: 'Catatan (Opsional)',
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 24),

              // Submit Button
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  onPressed: _isLoading
                      ? null
                      : () => _saveTransaction(allCategories),
                  icon: _isLoading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.save),
                  label: Text(
                    isEdit ? 'Simpan Perubahan' : 'Catat Transaksi',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2E7D32),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
