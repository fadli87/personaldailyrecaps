import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:table_calendar/table_calendar.dart';
import '../models/debt.dart';
import '../models/task_models.dart';
import '../providers/finance_providers.dart';
import '../providers/task_providers.dart';
import '../services/debt_service.dart';
import '../services/notification_service.dart';

class RencanaScreen extends ConsumerStatefulWidget {
  const RencanaScreen({super.key});

  @override
  ConsumerState<RencanaScreen> createState() => _RencanaScreenState();
}

class _RencanaScreenState extends ConsumerState<RencanaScreen> {
  int _tabIndex = 0; // 0 = Hari Ini, 1 = Planner
  final _quickTitleCtrl = TextEditingController();

  DateTime _focusedDay = DateTime.now();
  DateTime _selectedDay = DateTime(
    DateTime.now().year,
    DateTime.now().month,
    DateTime.now().day,
  );
  CalendarFormat _calendarFormat = CalendarFormat.week;
  Map<DateTime, List<TaskViewItem>> _monthTasks = {};

  @override
  void initState() {
    super.initState();
    Future.microtask(_loadMonthTasks);
  }

  @override
  void dispose() {
    _quickTitleCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadMonthTasks() async {
    final map =
        await ref.read(taskServiceProvider).getTasksForMonth(_focusedDay);
    if (mounted) {
      setState(() => _monthTasks = map);
    }
  }

  void _refreshAll() {
    ref.invalidate(todayTasksProvider);
    ref.invalidate(todayTaskSummaryProvider);
    ref.invalidate(taskCategoriesProvider);
    _loadMonthTasks();
  }

  Future<void> _quickAdd() async {
    final title = _quickTitleCtrl.text.trim();
    if (title.isEmpty) return;
    _quickTitleCtrl.clear();
    final targetDate = _tabIndex == 1 ? _selectedDay : DateTime.now();
    await ref.read(taskServiceProvider).saveTask(
          DailyTask.create(title: title, dueDate: targetDate),
        );
    _refreshAll();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        title: const Text('Rencana & Tugas'),
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
        elevation: 0,
        actions: [
          IconButton(
            tooltip: 'Pengaturan Pengingat',
            icon: const Icon(Icons.notifications_outlined),
            onPressed: _showReminderSettingsDialog,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showTaskFormSheet(
          initialDate: _tabIndex == 1 ? _selectedDay : DateTime.now(),
        ),
        icon: const Icon(Icons.add),
        label: const Text('Tugas Baru'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(
                  value: 0,
                  label: Text('Hari Ini'),
                  icon: Icon(Icons.today_outlined),
                ),
                ButtonSegment(
                  value: 1,
                  label: Text('Planner'),
                  icon: Icon(Icons.calendar_month_outlined),
                ),
              ],
              selected: {_tabIndex},
              onSelectionChanged: (s) {
                setState(() => _tabIndex = s.first);
                if (s.first == 1) _loadMonthTasks();
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _quickTitleCtrl,
                    textInputAction: TextInputAction.done,
                    onSubmitted: (_) => _quickAdd(),
                    decoration: InputDecoration(
                      hintText: _tabIndex == 1
                          ? 'Tambah cepat untuk ${DateFormat('d MMM', 'id_ID').format(_selectedDay)}...'
                          : 'Tambah tugas cepat hari ini (Enter)...',
                      filled: true,
                      fillColor: Colors.white,
                      contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 12),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: BorderSide(color: Colors.grey.shade300),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                SizedBox(
                  height: 48,
                  width: 48,
                  child: ElevatedButton(
                    onPressed: _quickAdd,
                    style: ElevatedButton.styleFrom(
                      padding: EdgeInsets.zero,
                      backgroundColor: const Color(0xFF2563EB),
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: const Icon(Icons.send_rounded, size: 20),
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: _tabIndex == 0 ? _buildTodayTab() : _buildPlannerTab(),
          ),
        ],
      ),
    );
  }

  Widget _buildTodayTab() {
    final todayAsync = ref.watch(todayTasksProvider);
    final serviceDueAsync = ref.watch(serviceDueProvider);

    return todayAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('Gagal memuat tugas: $e')),
      data: (data) {
        final overdue = data.overdue;
        final todayTasks = data.todayTasks;

        return RefreshIndicator(
          onRefresh: () async => _refreshAll(),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
            children: [
              if (overdue.isNotEmpty) ...[
                Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF2F2),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: const Color(0xFFFCA5A5)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.warning_amber_rounded,
                              color: Colors.red.shade700, size: 18),
                          const SizedBox(width: 6),
                          Text(
                            'Terlambat (${overdue.length})',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Colors.red.shade800,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ...overdue.map((item) => _buildTaskCard(
                            item,
                            DateTime.now(),
                            isOverdueCard: true,
                          )),
                    ],
                  ),
                ),
              ],
              if (todayTasks.isEmpty && overdue.isEmpty)
                Card(
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                  child: const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(
                      child: Text(
                        'Belum ada tugas untuk hari ini.\nKetik judul di atas lalu tekan Enter untuk menambah cepat.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.black54),
                      ),
                    ),
                  ),
                )
              else
                ...todayTasks.map((item) => _buildTaskCard(item, DateTime.now())),
              // Saran servis berkala motor (opsional, satu ketuk jadi tugas)
              serviceDueAsync.when(
                loading: () => const SizedBox.shrink(),
                error: (_, __) => const SizedBox.shrink(),
                data: (dueList) {
                  final urgent = dueList.where((d) => d.isUrgent).toList();
                  if (urgent.isEmpty) return const SizedBox.shrink();
                  return Card(
                    margin: const EdgeInsets.only(top: 12),
                    color: const Color(0xFFFFFBEB),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: const BorderSide(color: Color(0xFFFCD34D)),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Saran Servis Motor Mendekati Jatuh Tempo',
                            style: TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 13,
                              color: Color(0xFF92400E),
                            ),
                          ),
                          const SizedBox(height: 8),
                          ...urgent.take(3).map((d) => Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        d.item.name,
                                        style: const TextStyle(
                                          fontSize: 13,
                                          color: Color(0xFF0F172A),
                                        ),
                                      ),
                                    ),
                                    TextButton(
                                      onPressed: () async {
                                        await ref
                                            .read(taskServiceProvider)
                                            .saveTask(DailyTask.create(
                                              title: 'Servis: ${d.item.name}',
                                              category: 'Ojol/Kendaraan',
                                              dueDate: DateTime.now(),
                                              linkedType: 'service_item',
                                              linkedId: d.item.id,
                                            ));
                                        _refreshAll();
                                      },
                                      child: const Text('Jadikan tugas'),
                                    ),
                                  ],
                                ),
                              )),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildPlannerTab() {
    final dayKey =
        DateTime(_selectedDay.year, _selectedDay.month, _selectedDay.day);
    final selectedTasks = _monthTasks[dayKey] ?? const <TaskViewItem>[];

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
      children: [
        Card(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          child: TableCalendar<TaskViewItem>(
            locale: 'id_ID',
            firstDay: DateTime(2024, 1, 1),
            lastDay: DateTime(2030, 12, 31),
            focusedDay: _focusedDay,
            calendarFormat: _calendarFormat,
            availableCalendarFormats: const {
              CalendarFormat.week: 'Minggu',
              CalendarFormat.month: 'Bulan',
            },
            selectedDayPredicate: (day) => isSameDay(day, _selectedDay),
            eventLoader: (day) {
              final k = DateTime(day.year, day.month, day.day);
              return _monthTasks[k] ?? const [];
            },
            onFormatChanged: (fmt) => setState(() => _calendarFormat = fmt),
            onDaySelected: (selected, focused) {
              setState(() {
                _selectedDay =
                    DateTime(selected.year, selected.month, selected.day);
                _focusedDay = focused;
              });
            },
            onPageChanged: (focused) {
              _focusedDay = focused;
              _loadMonthTasks();
            },
          ),
        ),
        const SizedBox(height: 12),
        Text(
          DateFormat('EEEE, d MMMM yyyy', 'id_ID').format(_selectedDay),
          style: const TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 14,
            color: Color(0xFF0F172A),
          ),
        ),
        const SizedBox(height: 8),
        if (selectedTasks.isEmpty)
          Card(
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
            child: const Padding(
              padding: EdgeInsets.all(20),
              child: Center(
                child: Text(
                  'Tidak ada tugas pada tanggal ini.',
                  style: TextStyle(color: Colors.black54),
                ),
              ),
            ),
          )
        else
          ...selectedTasks.map((item) => _buildTaskCard(item, _selectedDay)),
      ],
    );
  }

  Widget _buildTaskCard(
    TaskViewItem item,
    DateTime occurrenceDate, {
    bool isOverdueCard = false,
  }) {
    final t = item.task;
    Color priorityColor = Colors.blueGrey;
    if (t.priority == 2) priorityColor = Colors.red.shade700;
    if (t.priority == 0) priorityColor = Colors.grey.shade600;

    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: isOverdueCard ? Colors.red.shade200 : Colors.grey.shade200,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                SizedBox(
                  width: 48,
                  height: 48,
                  child: Checkbox(
                    value: item.isCompleted,
                    onChanged: (val) async {
                      await ref.read(taskServiceProvider).toggleTaskCompletion(
                            t,
                            occurrenceDate,
                            val ?? false,
                          );
                      _refreshAll();
                    },
                  ),
                ),
                Expanded(
                  child: InkWell(
                    onTap: () => _showTaskFormSheet(existing: item),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            t.title,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: item.isCompleted
                                  ? Colors.grey
                                  : const Color(0xFF0F172A),
                              decoration: item.isCompleted
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFE2E8F0),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  t.category,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: Color(0xFF1E293B),
                                  ),
                                ),
                              ),
                              if (t.priority != 1)
                                Text(
                                  t.priorityLabel,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.bold,
                                    color: priorityColor,
                                  ),
                                ),
                              if (t.dueTime != null)
                                Text(
                                  t.dueTime!,
                                  style: const TextStyle(
                                      fontSize: 11, color: Colors.black54),
                                ),
                              if (t.isRepeating)
                                const Icon(Icons.repeat_rounded,
                                    size: 14, color: Color(0xFF2563EB)),
                              if (isOverdueCard)
                                Text(
                                  DateFormat('d MMM', 'id_ID')
                                      .format(t.dueDate),
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.red.shade700,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                PopupMenuButton<String>(
                  icon: const Icon(Icons.more_vert, size: 20),
                  onSelected: (action) async {
                    if (action == 'edit') {
                      _showTaskFormSheet(existing: item);
                    } else if (action == 'move') {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: t.dueDate,
                        firstDate: DateTime(2024),
                        lastDate: DateTime(2030),
                      );
                      if (picked != null) {
                        await ref
                            .read(taskServiceProvider)
                            .moveTaskDate(t, picked);
                        _refreshAll();
                      }
                    } else if (action == 'delete') {
                      await ref.read(taskServiceProvider).softDeleteTask(t.id);
                      _refreshAll();
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('Ubah')),
                    PopupMenuItem(
                        value: 'move', child: Text('Pindah Tanggal')),
                    PopupMenuItem(value: 'delete', child: Text('Hapus')),
                  ],
                ),
              ],
            ),
            if (item.subitems.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(left: 44, right: 8, bottom: 6),
                child: Column(
                  children: item.subitems
                      .map((sub) => InkWell(
                            onTap: () async {
                              await ref
                                  .read(taskServiceProvider)
                                  .toggleSubitem(sub, !sub.done);
                              _refreshAll();
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 4),
                              child: Row(
                                children: [
                                  Icon(
                                    sub.done
                                        ? Icons.check_box
                                        : Icons.check_box_outline_blank,
                                    size: 18,
                                    color: sub.done
                                        ? const Color(0xFF16A34A)
                                        : Colors.grey.shade600,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      sub.title,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: sub.done
                                            ? Colors.grey
                                            : const Color(0xFF334155),
                                        decoration: sub.done
                                            ? TextDecoration.lineThrough
                                            : null,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ))
                      .toList(),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showTaskFormSheet({
    TaskViewItem? existing,
    DateTime? initialDate,
  }) async {
    final categories = await ref.read(taskServiceProvider).getCategories();
    final debts = await DebtService().getDebts();
    if (!mounted) return;

    final t = existing?.task;
    final titleCtrl = TextEditingController(text: t?.title ?? '');
    final notesCtrl = TextEditingController(text: t?.notes ?? '');
    final customCatCtrl = TextEditingController();
    final subCtrl = TextEditingController();
    final subitems = <String>[
      if (existing != null) ...existing.subitems.map((s) => s.title),
    ];

    String category = t?.category ?? categories.first;
    int priority = t?.priority ?? 1;
    DateTime dueDate = t?.dueDate ?? initialDate ?? DateTime.now();
    TimeOfDay? dueTime;
    if (t?.dueTime != null && t!.dueTime!.contains(':')) {
      final p = t.dueTime!.split(':');
      dueTime = TimeOfDay(
        hour: int.tryParse(p[0]) ?? 7,
        minute: int.tryParse(p[1]) ?? 0,
      );
    }
    String repeatType = 'NONE';
    if (t?.repeatRule == 'DAILY') {
      repeatType = 'DAILY';
    } else if (t?.repeatRule?.startsWith('WEEKLY') == true) {
      repeatType = 'WEEKLY';
    } else if (t?.repeatRule?.startsWith('MONTHLY') == true) {
      repeatType = 'MONTHLY';
    }
    String? linkedDebtId = t?.linkedType == 'debt' ? t?.linkedId : null;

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
                Text(
                  t == null ? 'Tugas Baru' : 'Ubah Tugas',
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Judul Tugas',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: notesCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Catatan (opsional)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue:
                            categories.contains(category) ? category : null,
                        decoration: const InputDecoration(
                          labelText: 'Kategori',
                          border: OutlineInputBorder(),
                        ),
                        items: categories
                            .map((c) =>
                                DropdownMenuItem(value: c, child: Text(c)))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setSheetState(() => category = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: 'Tambah kategori baru',
                      icon: const Icon(Icons.add_circle_outline),
                      onPressed: () async {
                        final added = await showDialog<String>(
                          context: ctx,
                          builder: (dCtx) => AlertDialog(
                            title: const Text('Kategori Tugas Baru'),
                            content: TextField(
                              controller: customCatCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Nama kategori',
                                border: OutlineInputBorder(),
                              ),
                            ),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(dCtx),
                                child: const Text('Batal'),
                              ),
                              ElevatedButton(
                                onPressed: () => Navigator.pop(
                                    dCtx, customCatCtrl.text.trim()),
                                child: const Text('Tambah'),
                              ),
                            ],
                          ),
                        );
                        if (added != null && added.isNotEmpty) {
                          await ref
                              .read(taskServiceProvider)
                              .addCustomCategory(added);
                          if (!categories.contains(added)) {
                            categories.add(added);
                          }
                          setSheetState(() => category = added);
                        }
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.calendar_today, size: 16),
                        label: Text(
                            DateFormat('d MMM yyyy', 'id_ID').format(dueDate)),
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: ctx,
                            initialDate: dueDate,
                            firstDate: DateTime(2024),
                            lastDate: DateTime(2030),
                          );
                          if (picked != null) {
                            setSheetState(() => dueDate = picked);
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.access_time, size: 16),
                        label: Text(dueTime != null
                            ? '${dueTime!.hour.toString().padLeft(2, '0')}:${dueTime!.minute.toString().padLeft(2, '0')}'
                            : 'Jam (opsional)'),
                        onPressed: () async {
                          final picked = await showTimePicker(
                            context: ctx,
                            initialTime:
                                dueTime ?? const TimeOfDay(hour: 7, minute: 0),
                          );
                          if (picked != null) {
                            setSheetState(() => dueTime = picked);
                          }
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<int>(
                        initialValue: priority,
                        decoration: const InputDecoration(
                          labelText: 'Prioritas',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(value: 0, child: Text('Rendah')),
                          DropdownMenuItem(value: 1, child: Text('Normal')),
                          DropdownMenuItem(value: 2, child: Text('Tinggi')),
                        ],
                        onChanged: (v) {
                          if (v != null) setSheetState(() => priority = v);
                        },
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: repeatType,
                        decoration: const InputDecoration(
                          labelText: 'Pengulangan',
                          border: OutlineInputBorder(),
                        ),
                        items: const [
                          DropdownMenuItem(value: 'NONE', child: Text('Sekali')),
                          DropdownMenuItem(
                              value: 'DAILY', child: Text('Harian')),
                          DropdownMenuItem(
                              value: 'WEEKLY', child: Text('Mingguan')),
                          DropdownMenuItem(
                              value: 'MONTHLY', child: Text('Bulanan')),
                        ],
                        onChanged: (v) {
                          if (v != null) setSheetState(() => repeatType = v);
                        },
                      ),
                    ),
                  ],
                ),
                if (debts.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String?>(
                    initialValue: linkedDebtId,
                    decoration: const InputDecoration(
                      labelText: 'Tautkan ke Hutang (opsional, pengingat)',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('Tidak ditautkan'),
                      ),
                      ...debts.map((Debt d) => DropdownMenuItem<String?>(
                            value: d.id,
                            child: Text(d.name),
                          )),
                    ],
                    onChanged: (v) => setSheetState(() => linkedDebtId = v),
                  ),
                ],
                const SizedBox(height: 12),
                const Text(
                  'Subtugas / Checklist (opsional)',
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 12),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: subCtrl,
                        decoration: const InputDecoration(
                          hintText: 'Tambah item checklist...',
                          border: OutlineInputBorder(),
                          contentPadding: EdgeInsets.symmetric(
                              horizontal: 12, vertical: 10),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      onPressed: () {
                        final st = subCtrl.text.trim();
                        if (st.isEmpty) return;
                        subCtrl.clear();
                        setSheetState(() => subitems.add(st));
                      },
                      child: const Text('Tambah'),
                    ),
                  ],
                ),
                ...List.generate(
                  subitems.length,
                  (i) => ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(subitems[i]),
                    trailing: IconButton(
                      icon: const Icon(Icons.close, size: 18),
                      onPressed: () =>
                          setSheetState(() => subitems.removeAt(i)),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                ElevatedButton(
                  onPressed: () async {
                    final title = titleCtrl.text.trim();
                    if (title.isEmpty) return;

                    String? rrule;
                    if (repeatType == 'DAILY') {
                      rrule = 'DAILY';
                    } else if (repeatType == 'WEEKLY') {
                      const map = {
                        1: 'MO',
                        2: 'TU',
                        3: 'WE',
                        4: 'TH',
                        5: 'FR',
                        6: 'SA',
                        7: 'SU',
                      };
                      rrule = 'WEEKLY;BYDAY=${map[dueDate.weekday]}';
                    } else if (repeatType == 'MONTHLY') {
                      rrule = 'MONTHLY;BYMONTHDAY=${dueDate.day}';
                    }

                    final dueTimeStr = dueTime != null
                        ? '${dueTime!.hour.toString().padLeft(2, '0')}:${dueTime!.minute.toString().padLeft(2, '0')}'
                        : null;

                    final toSave = t != null
                        ? t.copyWith(
                            title: title,
                            notes: notesCtrl.text.trim().isEmpty
                                ? null
                                : notesCtrl.text.trim(),
                            category: category,
                            priority: priority,
                            dueDate: dueDate,
                            dueTime: dueTimeStr,
                            clearDueTime: dueTimeStr == null,
                            repeatRule: rrule,
                            clearRepeatRule: rrule == null,
                            linkedType: linkedDebtId != null ? 'debt' : null,
                            linkedId: linkedDebtId,
                          )
                        : DailyTask.create(
                            title: title,
                            notes: notesCtrl.text.trim().isEmpty
                                ? null
                                : notesCtrl.text.trim(),
                            category: category,
                            priority: priority,
                            dueDate: dueDate,
                            dueTime: dueTimeStr,
                            repeatRule: rrule,
                            linkedType: linkedDebtId != null ? 'debt' : null,
                            linkedId: linkedDebtId,
                          );

                    await ref.read(taskServiceProvider).saveTask(
                          toSave,
                          subitemTitles: subitems,
                        );
                    _refreshAll();
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: const Text('Simpan Tugas'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showReminderSettingsDialog() async {
    final currentHHmm =
        await ref.read(taskServiceProvider).getMorningReminderTime();
    if (!mounted) return;
    final p = currentHHmm.split(':');
    TimeOfDay selected = TimeOfDay(
      hour: int.tryParse(p[0]) ?? 7,
      minute: p.length > 1 ? (int.tryParse(p[1]) ?? 0) : 0,
    );

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlgState) => AlertDialog(
          title: const Text('Pengingat Tugas Harian'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Pengingat lokal membantu mengingatkan tugas harian tanpa server. Pada HP Xiaomi/HyperOS, aktifkan izin "Autostart" dan "Tanpa pembatasan baterai" agar pengingat tidak tertunda.',
                style: TextStyle(fontSize: 12, color: Colors.black87),
              ),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text('Jam pengingat pagi:'),
                  TextButton(
                    onPressed: () async {
                      final picked = await showTimePicker(
                        context: ctx,
                        initialTime: selected,
                      );
                      if (picked != null) {
                        setDlgState(() => selected = picked);
                      }
                    },
                    child: Text(
                      '${selected.hour.toString().padLeft(2, '0')}:${selected.minute.toString().padLeft(2, '0')}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                icon: const Icon(Icons.notifications_active_outlined, size: 18),
                label: const Text('Aktifkan Izin Notifikasi'),
                onPressed: () async {
                  await NotificationService.requestPermission();
                },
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
                final hhmm =
                    '${selected.hour.toString().padLeft(2, '0')}:${selected.minute.toString().padLeft(2, '0')}';
                await ref
                    .read(taskServiceProvider)
                    .setMorningReminderTime(hhmm);
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Simpan'),
            ),
          ],
        ),
      ),
    );
  }
}
