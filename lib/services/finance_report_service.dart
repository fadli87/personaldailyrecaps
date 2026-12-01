import '../logic/ledger_math.dart';
import 'category_service.dart';
import 'ledger_service.dart';
import 'local_db.dart';

class FinanceMonthSummary {
  final DateTime month;
  final Map<String, ActivityProfit> activityProfits;
  final WorkResultSummary workResult;
  final int totalIncome;
  final int totalExpense;
  final int totalVehicleCost;
  final int unallocatedVehicleCost;
  final int pendingIncome;
  final double totalKm;
  final double kmKanvasing;
  final double kmOjol;
  final double kmPribadi;
  final double jamOnlineOjol;
  final double? ojolIncomePerKm;
  final double? ojolIncomePerHour;
  final double? biayaMotorPerKm;
  final int legacyOjolNetEarning;

  const FinanceMonthSummary({
    required this.month,
    required this.activityProfits,
    required this.workResult,
    required this.totalIncome,
    required this.totalExpense,
    required this.totalVehicleCost,
    required this.unallocatedVehicleCost,
    required this.pendingIncome,
    required this.totalKm,
    required this.kmKanvasing,
    required this.kmOjol,
    required this.kmPribadi,
    required this.jamOnlineOjol,
    this.ojolIncomePerKm,
    this.ojolIncomePerHour,
    this.biayaMotorPerKm,
    required this.legacyOjolNetEarning,
  });

  int get netCashflow => totalIncome - totalExpense;
}

class DailyCashflowPoint {
  final DateTime date;
  final int income;
  final int expense;

  const DailyCashflowPoint({
    required this.date,
    required this.income,
    required this.expense,
  });

  int get net => income - expense;
}

class LedgerPeriodReport {
  final DateTime startDate;
  final DateTime endDate;
  final int totalIncome;
  final int totalExpense;
  final WorkResultSummary workResult;
  final double totalKm;
  final double totalLiter;
  final double efisiensiKmPerLiter;
  final Map<String, double> incomeByCategory;
  final List<DailyCashflowPoint> dailyPoints;

  const LedgerPeriodReport({
    required this.startDate,
    required this.endDate,
    required this.totalIncome,
    required this.totalExpense,
    required this.workResult,
    required this.totalKm,
    required this.totalLiter,
    required this.efisiensiKmPerLiter,
    required this.incomeByCategory,
    required this.dailyPoints,
  });

  int get netEarning => totalIncome - totalExpense;
}

class DashboardLedgerSnapshot {
  final LedgerPeriodReport currentMonth;
  final LedgerPeriodReport previousMonth;
  final LedgerPeriodReport last7Days;

  const DashboardLedgerSnapshot({
    required this.currentMonth,
    required this.previousMonth,
    required this.last7Days,
  });
}

class FinanceReportService {
  final LedgerService ledgerService;
  final CategoryService categoryService;

  FinanceReportService({
    required this.ledgerService,
    CategoryService? categoryService,
  }) : categoryService = categoryService ?? CategoryService();

  Future<({Set<String> workIncome, Set<String> vehicleCost})>
      _loadCustomWorkCategorySets() async {
    final custom = await categoryService.getCustomCategoriesByGroup();
    return (
      workIncome: (custom[CategoryGroups.pemasukanKerja] ?? const <String>[])
          .toSet(),
      vehicleCost: (custom[CategoryGroups.biayaKendaraan] ?? const <String>[])
          .toSet(),
    );
  }

  Future<FinanceMonthSummary> monthSummary(DateTime month,
          {String? vehicleId}) =>
      getMonthSummary(month, vehicleId: vehicleId);

  Future<FinanceMonthSummary> getMonthSummary(DateTime month,
      {String? vehicleId}) async {
    final startDate = DateTime(month.year, month.month, 1);
    final endDate = DateTime(month.year, month.month + 1, 0);

    // 1. Ambil transaksi bulan itu (cleared & pending)
    final allTxs = await ledgerService.getTransactions(
      startDate: startDate,
      endDate: endDate,
      vehicleId: vehicleId,
    );

    final ledgerTxs = allTxs
        .map((t) => LedgerTx(
              kind: t.kind,
              amount: t.amount,
              activity: t.activity,
              status: t.status,
              category: t.category,
            ))
        .toList();

    // 2. Ambil log kendaraan bulan itu
    final logs =
        await ledgerService.getVehicleLogsMonth(month, vehicleId: vehicleId);
    double kmKanvasing = 0;
    double kmOjol = 0;
    double kmPribadi = 0;
    double jamOnlineOjol = 0;

    for (final l in logs) {
      if (l.kmKanvasing > 0) kmKanvasing += l.kmKanvasing;
      if (l.kmOjol > 0) kmOjol += l.kmOjol;
      if (l.kmPribadi > 0) kmPribadi += l.kmPribadi;
      if (l.jamOnlineOjol != null && l.jamOnlineOjol! > 0) {
        jamOnlineOjol += l.jamOnlineOjol!;
      }
    }

    final totalKm = await _computeSafeKmForPeriod(
      startDate,
      endDate,
      vehicleId: vehicleId,
    );
    final customCats = await _loadCustomWorkCategorySets();
    final totalVehicleCost = sumVehicleCost(ledgerTxs);
    final pendingIncome = sumPendingIncome(ledgerTxs);
    final workResult = computeWorkResult(
      ledgerTxs,
      customWorkIncomeCategories: customCats.workIncome,
      customVehicleCostCategories: customCats.vehicleCost,
    );

    int totalIncome = 0;
    int totalExpense = 0;
    for (final t in ledgerTxs) {
      if (t.status != 'cleared' || t.kind == 'transfer') continue;
      if (isDebtPaymentCategory(t.category)) continue;
      if (t.kind == 'income') {
        totalIncome += t.amount;
      } else if (t.kind == 'expense') {
        totalExpense += t.amount;
      }
    }

    // 3. Alokasi biaya motor (dipertahankan untuk kompatibilitas unit test lama;
    // UI kini memakai workResult langsung tanpa alokasi per pekerjaan)
    Map<String, int> allocated;
    int unallocatedVehicleCost = 0;
    final kmSumParts = kmKanvasing + kmOjol + kmPribadi;

    if (kmSumParts <= 0 && totalVehicleCost > 0) {
      unallocatedVehicleCost = totalVehicleCost;
      allocated = {'kanvasing': 0, 'ojol': 0, 'pribadi': 0};
    } else {
      allocated = allocateVehicleCost(
        totalCost: totalVehicleCost,
        kmKanvasing: kmKanvasing,
        kmOjol: kmOjol,
        kmPribadi: kmPribadi,
      );
    }

    // 4. Hitung profit per aktivitas (hanya cleared)
    final activityProfits = computeActivityProfits(
      txs: ledgerTxs,
      allocatedVehicleCost: allocated,
    );

    // 5. Efisiensi
    final ojolIncome = workResult.penghasilanOjol;
    final ojolIncomePerKm = perUnit(ojolIncome, kmOjol);
    final ojolIncomePerHour = perUnit(ojolIncome, jamOnlineOjol);
    final biayaMotorPerKm = perUnit(totalVehicleCost, totalKm);

    return FinanceMonthSummary(
      month: month,
      activityProfits: activityProfits,
      workResult: workResult,
      totalIncome: totalIncome,
      totalExpense: totalExpense,
      totalVehicleCost: totalVehicleCost,
      unallocatedVehicleCost: unallocatedVehicleCost,
      pendingIncome: pendingIncome,
      totalKm: totalKm,
      kmKanvasing: kmKanvasing,
      kmOjol: kmOjol,
      kmPribadi: kmPribadi,
      jamOnlineOjol: jamOnlineOjol,
      ojolIncomePerKm: ojolIncomePerKm,
      ojolIncomePerHour: ojolIncomePerHour,
      biayaMotorPerKm: biayaMotorPerKm,
      legacyOjolNetEarning: 0,
    );
  }

  /// Laporan periode berbasis LEDGER (Tahap 1 Poin I & J):
  /// - Pemasukan, pengeluaran, laba bersih dari tabel `transactions` (cleared, non-transfer).
  /// - Jarak tempuh & BBM dari `vehicle_logs` dan `fuel_fillings`, selalu >= 0.
  Future<LedgerPeriodReport> getPeriodReport(
    DateTime startDate,
    DateTime endDate, {
    String? vehicleId,
  }) async {
    final start = DateTime(startDate.year, startDate.month, startDate.day);
    final end = DateTime(endDate.year, endDate.month, endDate.day);

    final txs = await ledgerService.getTransactions(
      startDate: start,
      endDate: end,
      vehicleId: vehicleId,
    );

    final ledgerTxs = <LedgerTx>[];
    int totalIncome = 0;
    int totalExpense = 0;
    final incomeByCat = <String, int>{};
    final dailyIncome = <String, int>{};
    final dailyExpense = <String, int>{};

    for (final t in txs) {
      ledgerTxs.add(LedgerTx(
        kind: t.kind,
        amount: t.amount,
        activity: t.activity,
        status: t.status,
        category: t.category,
      ));

      if (t.status != 'cleared' || t.kind == 'transfer') continue;
      if (isDebtPaymentCategory(t.category)) continue;

      final dayKey = t.tanggal.toIso8601String().split('T').first;
      if (t.kind == 'income') {
        totalIncome += t.amount;
        dailyIncome[dayKey] = (dailyIncome[dayKey] ?? 0) + t.amount;
        final label = (t.category != null && t.category!.trim().isNotEmpty)
            ? t.category!.trim()
            : (t.activity == 'ojol'
                ? 'Penghasilan ojol'
                : (t.activity == 'kanvasing' ? 'Pekerjaan / Sales' : 'Lainnya'));
        incomeByCat[label] = (incomeByCat[label] ?? 0) + t.amount;
      } else if (t.kind == 'expense') {
        totalExpense += t.amount;
        dailyExpense[dayKey] = (dailyExpense[dayKey] ?? 0) + t.amount;
      }
    }

    final customCats = await _loadCustomWorkCategorySets();
    final workResult = computeWorkResult(
      ledgerTxs,
      customWorkIncomeCategories: customCats.workIncome,
      customVehicleCostCategories: customCats.vehicleCost,
    );

    // Hitung jarak tempuh aman (>= 0) & total BBM dari fuel_fillings
    final totalKm =
        await _computeSafeKmForPeriod(start, end, vehicleId: vehicleId);
    final totalLiter =
        await _computeSafeFuelLitersForPeriod(start, end, vehicleId: vehicleId);
    final efisiensi =
        (totalLiter > 0 && totalKm > 0) ? (totalKm / totalLiter) : 0.0;

    // Susun titik harian terurut naik
    final allDays = <String>{...dailyIncome.keys, ...dailyExpense.keys}.toList()
      ..sort();
    final dailyPoints = allDays.map((d) {
      return DailyCashflowPoint(
        date: DateTime.parse(d),
        income: dailyIncome[d] ?? 0,
        expense: dailyExpense[d] ?? 0,
      );
    }).toList();

    // Urutkan kontribusi kategori dari terbesar
    final sortedCatEntries = incomeByCat.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final incomeByCategory = <String, double>{
      for (final e in sortedCatEntries) e.key: e.value.toDouble(),
    };

    return LedgerPeriodReport(
      startDate: start,
      endDate: end,
      totalIncome: totalIncome,
      totalExpense: totalExpense,
      workResult: workResult,
      totalKm: totalKm,
      totalLiter: totalLiter,
      efisiensiKmPerLiter: efisiensi,
      incomeByCategory: incomeByCategory,
      dailyPoints: dailyPoints,
    );
  }

  Future<DashboardLedgerSnapshot> getDashboardSnapshot([DateTime? nowOverride]) async {
    final now = nowOverride ?? DateTime.now();
    final curStart = DateTime(now.year, now.month, 1);
    final curEnd = DateTime(now.year, now.month + 1, 0);
    final prevStart = DateTime(now.year, now.month - 1, 1);
    final prevEnd = DateTime(now.year, now.month, 0);
    final weekStart = DateTime(now.year, now.month, now.day)
        .subtract(const Duration(days: 6));
    final weekEnd = DateTime(now.year, now.month, now.day);

    final cur = await getPeriodReport(curStart, curEnd);
    final prev = await getPeriodReport(prevStart, prevEnd);
    final week = await getPeriodReport(weekStart, weekEnd);

    return DashboardLedgerSnapshot(
      currentMonth: cur,
      previousMonth: prev,
      last7Days: week,
    );
  }

  Future<double> _computeSafeKmForPeriod(
    DateTime start,
    DateTime end, {
    String? vehicleId,
  }) async {
    final db = await LocalDb.instance.database;
    final startStr = start.toIso8601String().split('T').first;
    final endStr = end.toIso8601String().split('T').first;

    final where = <String>[
      'deleted_at IS NULL',
      'tanggal >= ?',
      'tanggal <= ?',
    ];
    final args = <dynamic>[startStr, endStr];
    if (vehicleId != null) {
      where.add('vehicle_id = ?');
      args.add(vehicleId);
    }

    final rows = await db.query(
      'vehicle_logs',
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'vehicle_id ASC, tanggal ASC',
    );

    if (rows.isEmpty) return 0.0;

    // Kelompokkan per kendaraan agar odometer antar motor tidak tercampur
    final byVehicle = <String, List<Map<String, dynamic>>>{};
    for (final r in rows) {
      final vid = r['vehicle_id'] as String;
      byVehicle.putIfAbsent(vid, () => []).add(r);
    }

    double sumKm = 0.0;
    for (final entry in byVehicle.entries) {
      final vid = entry.key;
      final vLogs = entry.value;

      // Cari odometer terakhir sebelum periode untuk motor ini
      final prevRows = await db.query(
        'vehicle_logs',
        columns: ['odo_end'],
        where: 'vehicle_id = ? AND deleted_at IS NULL AND tanggal < ? AND odo_end > 0',
        whereArgs: [vid, startStr],
        orderBy: 'tanggal DESC',
        limit: 1,
      );
      double? prevOdo;
      if (prevRows.isNotEmpty) {
        prevOdo = (prevRows.first['odo_end'] as num?)?.toDouble();
      } else {
        final vRows = await db.query(
          'vehicles',
          columns: ['odo_initial'],
          where: 'id = ?',
          whereArgs: [vid],
          limit: 1,
        );
        if (vRows.isNotEmpty) {
          final init = (vRows.first['odo_initial'] as num?)?.toDouble() ?? 0.0;
          if (init > 0) prevOdo = init;
        }
      }

      final ordered = vLogs.map((r) {
        final odoEnd = (r['odo_end'] as num?)?.toDouble() ?? 0.0;
        final kmK = (r['km_kanvasing'] as num?)?.toDouble() ?? 0.0;
        final kmO = (r['km_ojol'] as num?)?.toDouble() ?? 0.0;
        final kmP = (r['km_pribadi'] as num?)?.toDouble() ?? 0.0;
        final kmTotal = (kmK > 0 ? kmK : 0.0) +
            (kmO > 0 ? kmO : 0.0) +
            (kmP > 0 ? kmP : 0.0);
        return (odoEnd: odoEnd, kmTotal: kmTotal);
      }).toList();

      sumKm += computeSafeDistanceKm(
        orderedLogs: ordered,
        previousOdoBeforePeriod: prevOdo,
      );
    }

    return sumKm < 0 ? 0.0 : sumKm;
  }

  Future<double> _computeSafeFuelLitersForPeriod(
    DateTime start,
    DateTime end, {
    String? vehicleId,
  }) async {
    final db = await LocalDb.instance.database;
    final hasTable = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table' AND name='fuel_fillings'",
    );
    if (hasTable.isEmpty) return 0.0;

    final startStr = start.toIso8601String().split('T').first;
    final endStr = end.toIso8601String().split('T').first;

    final where = <String>['tanggal >= ?', 'tanggal <= ?'];
    final args = <dynamic>[startStr, endStr];
    if (vehicleId != null) {
      where.add('vehicle_id = ?');
      args.add(vehicleId);
    }

    final rows = await db.query(
      'fuel_fillings',
      columns: ['liter'],
      where: where.join(' AND '),
      whereArgs: args,
    );

    double totalLiter = 0.0;
    for (final r in rows) {
      final l = (r['liter'] as num?)?.toDouble() ?? 0.0;
      if (l > 0) totalLiter += l;
    }
    return totalLiter < 0 ? 0.0 : totalLiter;
  }
}
