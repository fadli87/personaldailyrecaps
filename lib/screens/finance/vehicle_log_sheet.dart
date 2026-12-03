import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../models/vehicle.dart';
import '../../models/vehicle_log.dart';
import '../../providers/finance_providers.dart';

class VehicleLogSheet extends ConsumerStatefulWidget {
  final Vehicle vehicle;
  final VehicleLog? existingLog;

  const VehicleLogSheet({
    super.key,
    required this.vehicle,
    this.existingLog,
  });

  @override
  ConsumerState<VehicleLogSheet> createState() => _VehicleLogSheetState();
}

class _VehicleLogSheetState extends ConsumerState<VehicleLogSheet> {
  final _formKey = GlobalKey<FormState>();
  final _odoEndController = TextEditingController();
  final _noteController = TextEditingController();

  late DateTime _tanggal;
  double _previousOdo = 0;
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    if (widget.existingLog != null) {
      final l = widget.existingLog!;
      _tanggal = l.tanggal;
      _odoEndController.text = l.odoEnd.toStringAsFixed(1);
      _noteController.text = l.note ?? '';
    } else {
      _tanggal = DateTime.now();
    }
    _loadPreviousOdometer();
  }

  Future<void> _loadPreviousOdometer() async {
    final ledgerService = ref.read(ledgerServiceProvider);
    final current = await ledgerService.currentOdometer(widget.vehicle.id);
    if (mounted) {
      setState(() {
        _previousOdo = current;
        if (widget.existingLog == null && _odoEndController.text.isEmpty) {
          _odoEndController.text = current.toStringAsFixed(1);
        }
      });
    }
  }

  @override
  void dispose() {
    _odoEndController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _tanggal,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 30)),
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

  double get _currentDiff {
    if (_previousOdo <= 0) return 0;
    final odo = double.tryParse(_odoEndController.text) ?? _previousOdo;
    return odo >= _previousOdo ? odo - _previousOdo : 0;
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    final odoEnd = double.tryParse(_odoEndController.text);
    if (odoEnd == null) return;

    if (odoEnd < _previousOdo && widget.existingLog == null) {
      final confirm = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Odometer Lebih Kecil'),
          content: Text(
            'Odometer yang dimasukkan ($odoEnd km) lebih kecil dari odometer sebelumnya ($_previousOdo km). Tetap lanjutkan?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Batal'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange.shade800),
              child: const Text('Ya, Lanjutkan',
                  style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      );
      if (confirm != true) return;
    }

    final dailyKm =
        (_previousOdo > 0 && odoEnd >= _previousOdo) ? (odoEnd - _previousOdo) : 0.0;
    if (dailyKm > 300) {
      if (!mounted) return;
      final confirmLarge = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Jarak Harian Besar'),
          content: Text(
            'Selisih jarak hari ini mencapai ${dailyKm.toStringAsFixed(1)} km. Pastikan angka odometer ($odoEnd km) sudah benar dan bukan salah ketik.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Periksa Ulang'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.orange.shade800),
              child: const Text('Sudah Benar, Simpan',
                  style: TextStyle(color: Colors.white)),
            ),
          ],
        ),
      );
      if (confirmLarge != true) return;
    }

    setState(() => _isLoading = true);

    try {
      final ledgerService = ref.read(ledgerServiceProvider);
      final log = widget.existingLog != null
          ? widget.existingLog!.copyWith(
              tanggal: _tanggal,
              odoEnd: odoEnd,
              kmKanvasing: 0,
              kmOjol: 0,
              kmPribadi: dailyKm,
              jamOnlineOjol: null,
              note: _noteController.text.trim().isEmpty
                  ? null
                  : _noteController.text.trim(),
            )
          : VehicleLog.create(
              vehicleId: widget.vehicle.id,
              tanggal: _tanggal,
              odoEnd: odoEnd,
              kmKanvasing: 0,
              kmOjol: 0,
              kmPribadi: dailyKm,
              jamOnlineOjol: null,
              note: _noteController.text.trim().isEmpty
                  ? null
                  : _noteController.text.trim(),
            );

      await ledgerService.saveVehicleLog(log);

      ref.invalidate(monthSummaryProvider);
      ref.invalidate(serviceDueProvider);
      ref.invalidate(vehiclesProvider);

      if (mounted) {
        Navigator.pop(context, true);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Log km ${widget.vehicle.name} tersimpan'),
            backgroundColor: const Color(0xFF2E7D32),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal menyimpan log: $e'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final diff = _currentDiff;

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
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Catat Km: ${widget.vehicle.name}',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF0F172A),
                        ),
                      ),
                      Text(
                        'Odometer Sebelumnya: ${_previousOdo.toStringAsFixed(1)} km',
                        style: TextStyle(
                            fontSize: 12, color: Colors.grey.shade600),
                      ),
                    ],
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Tanggal & Odometer Akhir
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
                      controller: _odoEndController,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: 'Odometer Akhir (km)',
                        suffixText: 'km',
                        border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      onChanged: (_) => setState(() {}),
                      validator: (val) {
                        if (val == null || val.trim().isEmpty) {
                          return 'Wajib diisi';
                        }
                        final n = double.tryParse(val);
                        if (n == null || n < 0) {
                          return 'Angka tidak valid';
                        }
                        return null;
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Jarak Tempuh Hari Ini
              if (diff > 0) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.green.shade50,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: Colors.green.shade200),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Total Jarak Tempuh Hari Ini:',
                        style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
                      ),
                      Text(
                        '${diff.toStringAsFixed(1)} km',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 14,
                          color: Colors.green.shade900,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],

              // Catatan
              TextFormField(
                controller: _noteController,
                maxLines: 2,
                decoration: InputDecoration(
                  labelText: 'Catatan Harian (Opsional)',
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12)),
                ),
              ),
              const SizedBox(height: 24),

              // Submit
              SizedBox(
                width: double.infinity,
                height: 48,
                child: ElevatedButton.icon(
                  onPressed: _isLoading ? null : _submit,
                  icon: _isLoading
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.speed),
                  label: const Text(
                    'Simpan Log Odometer',
                    style: TextStyle(fontWeight: FontWeight.bold),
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
