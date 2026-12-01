import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:uuid/uuid.dart';
import '../../models/goal.dart';
import '../../providers/finance_providers.dart';
import '../home_screen.dart' show currency;

class GoalListScreen extends ConsumerWidget {
  const GoalListScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final goalsAsync = ref.watch(goalsProvider);

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text(
          'Target Pribadi (Goals)',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.add_circle_outline, color: Color(0xFF2E7D32)),
            tooltip: 'Tambah Target',
            onPressed: () => _openAddEditGoal(context, ref),
          ),
        ],
      ),
      body: goalsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('Gagal memuat target: $e')),
        data: (goals) {
          if (goals.isEmpty) {
            return Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.flag_outlined, size: 64, color: Colors.grey.shade400),
                  const SizedBox(height: 16),
                  const Text(
                    'Belum ada target keuangan aktif',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: Colors.black54),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Buat target seperti "Ambil Motor CB150R"\ndan pantau progres tabungan Anda.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 13, color: Colors.grey),
                  ),
                  const SizedBox(height: 20),
                  ElevatedButton.icon(
                    onPressed: () => _openAddEditGoal(context, ref),
                    icon: const Icon(Icons.add),
                    label: const Text('Buat Target Pertama'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: const Color(0xFF2E7D32),
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                ],
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(goalsProvider),
            child: ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: goals.length,
              separatorBuilder: (_, __) => const SizedBox(height: 14),
              itemBuilder: (context, index) {
                final g = goals[index];
                return _buildGoalCard(context, ref, g);
              },
            ),
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openAddEditGoal(context, ref),
        backgroundColor: const Color(0xFF2E7D32),
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('Target Baru', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
    );
  }

  void _openAddEditGoal(BuildContext context, WidgetRef ref, [Goal? goal]) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => AddEditGoalSheet(existingGoal: goal),
    ).then((saved) {
      if (saved == true) {
        ref.invalidate(goalsProvider);
      }
    });
  }

  Widget _buildGoalCard(BuildContext context, WidgetRef ref, Goal g) {
    final targetAmount = g.targetAmount ?? 0;
    final currentAmount = g.currentAmount;
    final progress = targetAmount > 0
        ? (currentAmount / targetAmount).clamp(0.0, 1.0)
        : 0.0;
    final percent = (progress * 100).toStringAsFixed(1);
    final remaining = (targetAmount - currentAmount).clamp(0, targetAmount);
    final isDone = currentAmount >= targetAmount && targetAmount > 0;

    // Hitungan kebutuhan bulanan
    int? monthlyRequirement;
    if (g.targetDate != null && !isDone && remaining > 0) {
      final now = DateTime.now();
      final monthsLeft = ((g.targetDate!.year - now.year) * 12 +
              (g.targetDate!.month - now.month))
          .clamp(1, 120);
      monthlyRequirement = (remaining / monthsLeft).ceil();
    }

    final targetDateStr = g.targetDate != null
        ? DateFormat('dd MMM yyyy', 'id_ID').format(g.targetDate!)
        : 'Tanpa batas waktu';

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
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
                    CircleAvatar(
                      backgroundColor: isDone ? const Color(0xFFDCFCE7) : const Color(0xFFE0F2FE),
                      radius: 20,
                      child: Icon(
                        isDone ? Icons.check_circle : (g.type == GoalType.savings ? Icons.savings_outlined : Icons.flag_outlined),
                        color: isDone ? const Color(0xFF16A34A) : const Color(0xFF0284C7),
                        size: 22,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          g.name,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                        ),
                        Text(
                          'Deadline: $targetDateStr',
                          style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                        ),
                      ],
                    ),
                  ],
                ),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert, size: 20, color: Colors.grey),
                  onSelected: (val) async {
                    if (val == 'edit') {
                      _openAddEditGoal(context, ref, g);
                    } else if (val == 'delete') {
                      final confirm = await showDialog<bool>(
                        context: context,
                        builder: (ctx) => AlertDialog(
                          title: const Text('Hapus Target?'),
                          content: Text('Target "${g.name}" akan dihapus. Saldo dompet tidak akan terpengaruh.'),
                          actions: [
                            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
                            FilledButton(
                              style: FilledButton.styleFrom(backgroundColor: Colors.red),
                              onPressed: () => Navigator.pop(ctx, true),
                              child: const Text('Hapus'),
                            ),
                          ],
                        ),
                      );
                      if (confirm == true) {
                        await ref.read(goalServiceProvider).softDeleteGoal(g.id);
                        ref.invalidate(goalsProvider);
                      }
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'edit', child: Row(children: [Icon(Icons.edit, size: 18), SizedBox(width: 8), Text('Ubah')])),
                    const PopupMenuItem(value: 'delete', child: Row(children: [Icon(Icons.delete, size: 18, color: Colors.red), SizedBox(width: 8), Text('Hapus', style: TextStyle(color: Colors.red))])),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),

            // Peringatan jika belum ada dompet tertaut (Tahap 1 Poin K)
            if (g.linkedAccountIds.isEmpty) ...[
              InkWell(
                onTap: () => _openAddEditGoal(context, ref, g),
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.amber.shade400),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.warning_amber_rounded,
                          size: 18, color: Colors.amber.shade800),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Belum ada dompet tertaut — ketuk untuk memilih dompet sumber.',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Colors.amber.shade900,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],

            // Progress Bar
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 10,
                backgroundColor: Colors.grey.shade200,
                color: isDone ? const Color(0xFF16A34A) : const Color(0xFF2E7D32),
              ),
            ),
            const SizedBox(height: 10),

            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Terkumpul: ${currency.format(currentAmount)}',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Color(0xFF2E7D32)),
                ),
                Text(
                  '$percent%',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: isDone ? const Color(0xFF16A34A) : Colors.black87,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Target: ${currency.format(targetAmount)}',
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
                Text(
                  isDone ? 'Lunas / Tercapai! 🎉' : 'Sisa: ${currency.format(remaining)}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: isDone ? FontWeight.bold : FontWeight.normal,
                    color: isDone ? const Color(0xFF16A34A) : Colors.red.shade700,
                  ),
                ),
              ],
            ),

            if (monthlyRequirement != null) ...[
              const Divider(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Rekomendasi Tabungan:', style: TextStyle(fontSize: 11, color: Colors.black54)),
                  Text(
                    'Perlu ${currency.format(monthlyRequirement)} / bulan',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: Color(0xFF0F172A)),
                  ),
                ],
              ),
            ],

            // Milestone Badges (25%, 50%, 75%, 100%)
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [25, 50, 75, 100].map((m) {
                final reached = (progress * 100) >= m;
                return Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: reached ? const Color(0xFFFEF3C7) : Colors.grey.shade100,
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: reached ? const Color(0xFFF59E0B) : Colors.grey.shade300,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        reached ? Icons.check_circle : Icons.radio_button_unchecked,
                        size: 13,
                        color: reached ? const Color(0xFFB45309) : Colors.grey,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        '$m%',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: reached ? const Color(0xFFB45309) : Colors.grey,
                        ),
                      ),
                    ],
                  ),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }
}

class AddEditGoalSheet extends ConsumerStatefulWidget {
  final Goal? existingGoal;
  const AddEditGoalSheet({super.key, this.existingGoal});

  @override
  ConsumerState<AddEditGoalSheet> createState() => _AddEditGoalSheetState();
}

class _AddEditGoalSheetState extends ConsumerState<AddEditGoalSheet> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _nameCtrl;
  late TextEditingController _targetAmountCtrl;
  late TextEditingController _startAmountCtrl;
  DateTime? _selectedTargetDate;
  bool _showOnHome = true;
  GoalType _selectedType = GoalType.savings;
  final List<String> _selectedAccountIds = [];

  @override
  void initState() {
    super.initState();
    final g = widget.existingGoal;
    _nameCtrl = TextEditingController(text: g?.name ?? 'Ambil Motor CB150R');
    _targetAmountCtrl = TextEditingController(text: g != null ? g.targetAmount.toString() : '5000000');
    _startAmountCtrl = TextEditingController(text: g?.startAmount.toString() ?? '0');
    _selectedTargetDate = g?.targetDate ?? DateTime(2027, 2, 28);
    _showOnHome = g?.showOnHome ?? true;
    _selectedType = g?.type ?? GoalType.savings;
    if (g != null) {
      _selectedAccountIds.addAll(g.linkedAccountIds);
    }
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _targetAmountCtrl.dispose();
    _startAmountCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final accountsAsync = ref.watch(activeAccountsProvider);
    final accounts = accountsAsync.value ?? [];

    final dateStr = _selectedTargetDate != null
        ? DateFormat('dd MMMM yyyy', 'id_ID').format(_selectedTargetDate!)
        : 'Pilih Batas Waktu';

    return Container(
      padding: EdgeInsets.only(
        top: 20,
        left: 20,
        right: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    widget.existingGoal == null ? 'Buat Target Baru' : 'Ubah Target',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              TextFormField(
                controller: _nameCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nama Target *',
                  hintText: 'Misal: Ambil Motor CB150R',
                  border: OutlineInputBorder(),
                ),
                validator: (v) => v == null || v.trim().isEmpty ? 'Nama target wajib diisi' : null,
              ),
              const SizedBox(height: 16),

              TextFormField(
                controller: _targetAmountCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Nominal Target (Rp) *',
                  prefixText: 'Rp ',
                  border: OutlineInputBorder(),
                ),
                validator: (v) {
                  final n = int.tryParse(v ?? '');
                  if (n == null || n <= 0) return 'Masukkan nominal yang valid (> 0)';
                  return null;
                },
              ),
              const SizedBox(height: 16),

              TextFormField(
                controller: _startAmountCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Baseline Saldo Awal (Rp)',
                  prefixText: 'Rp ',
                  helperText: 'Saldo awal saat target mulai dihitung (default 0)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),

              ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                shape: RoundedRectangleBorder(
                  side: BorderSide(color: Colors.grey.shade400),
                  borderRadius: BorderRadius.circular(8),
                ),
                leading: const Icon(Icons.calendar_today, color: Color(0xFF2E7D32)),
                title: const Text('Batas Waktu (Target Date)'),
                subtitle: Text(dateStr, style: const TextStyle(fontWeight: FontWeight.bold)),
                onTap: () async {
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: _selectedTargetDate ?? DateTime.now().add(const Duration(days: 90)),
                    firstDate: DateTime.now(),
                    lastDate: DateTime.now().add(const Duration(days: 365 * 10)),
                  );
                  if (picked != null) {
                    setState(() => _selectedTargetDate = picked);
                  }
                },
              ),
              const SizedBox(height: 16),

              const Text(
                'Tautkan ke Dompet / Rekening Sumber:',
                style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              const SizedBox(height: 4),
              const Text(
                'Saldo akun tertaut akan dihitung otomatis sebagai progres target.',
                style: TextStyle(fontSize: 11, color: Colors.grey),
              ),
              const SizedBox(height: 8),

              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: accounts.map((acc) {
                  final isSelected = _selectedAccountIds.contains(acc.id);
                  return FilterChip(
                    label: Text('${acc.name} (${acc.kindText})'),
                    selected: isSelected,
                    selectedColor: const Color(0xFFDCFCE7),
                    checkmarkColor: const Color(0xFF16A34A),
                    onSelected: (selected) {
                      setState(() {
                        if (selected) {
                          _selectedAccountIds.add(acc.id);
                        } else {
                          _selectedAccountIds.remove(acc.id);
                        }
                      });
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),

              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Tampilkan di Beranda & Ringkasan'),
                subtitle: const Text('Target aktif akan muncul di dashboard utama'),
                value: _showOnHome,
                onChanged: (v) => setState(() => _showOnHome = v),
              ),
              const SizedBox(height: 20),

              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton(
                  onPressed: _save,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2E7D32),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                  child: const Text('Simpan Target', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    if (_selectedAccountIds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
              'Pilih minimal 1 dompet tertaut agar progres target dapat dihitung.'),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }
    final now = DateTime.now();
    final targetAmount = int.parse(_targetAmountCtrl.text.trim());
    final startAmount = int.tryParse(_startAmountCtrl.text.trim()) ?? 0;

    final goal = Goal(
      id: widget.existingGoal?.id ?? const Uuid().v4(),
      name: _nameCtrl.text.trim(),
      type: _selectedType,
      targetAmount: targetAmount,
      startAmount: startAmount,
      startDate: widget.existingGoal?.startDate ?? now,
      targetDate: _selectedTargetDate,
      showOnHome: _showOnHome,
      status: widget.existingGoal?.status ?? 'active',
      linkedAccountIds: _selectedAccountIds,
      createdAt: widget.existingGoal?.createdAt ?? now,
      updatedAt: now,
    );

    await ref.read(goalServiceProvider).saveGoal(goal, _selectedAccountIds);
    if (mounted) Navigator.pop(context, true);
  }
}
