import 'package:flutter_test/flutter_test.dart';
import 'package:sf_daily_recap/logic/ledger_math.dart';
import 'package:sf_daily_recap/models/vehicle.dart';
import 'package:sf_daily_recap/models/vehicle_log.dart';
import 'package:sf_daily_recap/services/finance_report_service.dart';
import 'package:sf_daily_recap/services/ledger_schema.dart';
import 'package:sf_daily_recap/services/ledger_service.dart';
import 'package:sf_daily_recap/services/local_db.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late Database db;
  late LedgerService ledgerService;
  late FinanceReportService reportService;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    for (final s in ledgerSchemaStatements) {
      await db.execute(s);
    }
    await db.execute('''
      CREATE TABLE IF NOT EXISTS fuel_fillings (
        id TEXT PRIMARY KEY,
        vehicle_id TEXT NOT NULL,
        tanggal TEXT NOT NULL,
        liter REAL NOT NULL,
        cost INTEGER NOT NULL,
        odometer REAL NOT NULL DEFAULT 0,
        note TEXT,
        created_at TEXT,
        updated_at TEXT,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await LocalDb.ensureSchemaForTesting(db);
    LocalDb.setMockDatabase(db);

    ledgerService = LedgerService();
    reportService = FinanceReportService(ledgerService: ledgerService);
  });

  tearDown(() async {
    LocalDb.setMockDatabase(null);
    await db.close();
  });

  test('Poin O: log pertama motor dengan odo_initial 0 menghasilkan jarak 0 dan mengisi odo_initial',
      () async {
    final jupiter = Vehicle.create(name: 'Jupiter Z', odoInitial: 0);
    await ledgerService.saveVehicle(jupiter);

    final firstLog = VehicleLog.create(
      vehicleId: jupiter.id,
      tanggal: DateTime(2026, 12, 1),
      odoEnd: 74882,
      kmPribadi: 74882,
    );
    await ledgerService.saveVehicleLog(firstLog);

    final logRows = await db.query('vehicle_logs', where: 'vehicle_id = ?', whereArgs: [jupiter.id]);
    expect(logRows.length, 1);
    expect((logRows.first['km_pribadi'] as num).toDouble(), 0.0);

    final updatedV = await ledgerService.getVehicleById(jupiter.id);
    expect(updatedV?.odoInitial, 74882.0);

    final pureKm = computeSafeDistanceKm(
      orderedLogs: [(odoEnd: 74882.0, kmTotal: 74882.0)],
      previousOdoBeforePeriod: 0.0,
    );
    expect(pureKm, 0.0);
  });

  test('Poin Q: dua motor terpisah memiliki efisiensi berbeda; kurang dari 2 pengisian BBM menghasilkan null (-)',
      () async {
    final aerox = Vehicle.create(name: 'Aerox', odoInitial: 1700);
    final jupiter = Vehicle.create(name: 'Jupiter Z', odoInitial: 74882);
    await ledgerService.saveVehicle(aerox);
    await ledgerService.saveVehicle(jupiter);

    await ledgerService.saveVehicleLog(VehicleLog.create(
      vehicleId: aerox.id,
      tanggal: DateTime(2026, 12, 1),
      odoEnd: 1790,
      kmPribadi: 90,
    ));
    await ledgerService.saveVehicleLog(VehicleLog.create(
      vehicleId: jupiter.id,
      tanggal: DateTime(2026, 12, 2),
      odoEnd: 74912,
      kmPribadi: 30,
    ));

    // Aerox: 2 pengisian BBM dengan odometer berbeda -> (1790 - 1700) / 2.0 = 45.0 km/L
    await db.insert('fuel_fillings', {
      'id': 'f1',
      'vehicle_id': aerox.id,
      'tanggal': '2026-12-01',
      'liter': 2.5,
      'cost': 25000,
      'odometer': 1700.0,
    });
    await db.insert('fuel_fillings', {
      'id': 'f2',
      'vehicle_id': aerox.id,
      'tanggal': '2026-12-02',
      'liter': 2.0,
      'cost': 20000,
      'odometer': 1790.0,
    });

    // Jupiter Z: hanya 1 pengisian BBM -> efisiensi harus null ('-')
    await db.insert('fuel_fillings', {
      'id': 'f3',
      'vehicle_id': jupiter.id,
      'tanggal': '2026-12-02',
      'liter': 1.5,
      'cost': 15000,
      'odometer': 74912.0,
    });

    final list = await reportService.getPerVehicleTelemetry(
      DateTime(2026, 12, 1),
      DateTime(2026, 12, 7),
    );
    expect(list.length, 2);

    final aeroxTel = list.firstWhere((e) => e.vehicleId == aerox.id);
    final jupTel = list.firstWhere((e) => e.vehicleId == jupiter.id);

    expect(aeroxTel.distanceKm, 90.0);
    expect(aeroxTel.efficiencyKmPerLiter, closeTo(45.0, 0.01));
    expect(jupTel.distanceKm, 30.0);
    expect(jupTel.efficiencyKmPerLiter, isNull);
  });

  test('Poin R: laporan harian kendaraan memisahkan per motor, menandai anomali odometer turun, dan ekspor CSV',
      () async {
    final aerox = Vehicle.create(name: 'Aerox', odoInitial: 1700);
    await ledgerService.saveVehicle(aerox);

    await ledgerService.saveVehicleLog(VehicleLog.create(
      vehicleId: aerox.id,
      tanggal: DateTime(2026, 12, 1),
      odoEnd: 1750,
      kmPribadi: 50,
    ));
    // Anomali odometer turun pada hari berikutnya
    await ledgerService.saveVehicleLog(VehicleLog.create(
      vehicleId: aerox.id,
      tanggal: DateTime(2026, 12, 2),
      odoEnd: 1740,
      kmPribadi: 0,
    ));

    final report = await reportService.getVehicleDailyReport(
      DateTime(2026, 12, 1),
      DateTime(2026, 12, 7),
      vehicleId: aerox.id,
    );

    expect(report.rows.length, 2);
    expect(report.totalKm, 50.0);
    expect(report.periodEfficiencyKmPerLiter, isNull);

    final dec2 = report.rows.firstWhere((r) => r.tanggal == DateTime(2026, 12, 2));
    expect(dec2.hasAnomaly, isTrue);
    expect(dec2.anomalies.first, contains('Odometer turun'));

    final csv = report.toCsv();
    expect(csv, contains('Tanggal,Kendaraan,Odometer Akhir'));
    expect(csv, contains('2026-12-02,Aerox,1740.0'));
  });
}
