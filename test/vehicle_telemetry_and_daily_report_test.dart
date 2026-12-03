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
        daily_recap_id TEXT NOT NULL DEFAULT '',
        tanggal TEXT NOT NULL,
        liter REAL NOT NULL,
        harga_per_liter REAL NOT NULL DEFAULT 0,
        total_biaya REAL NOT NULL DEFAULT 0,
        odometer REAL,
        catatan TEXT,
        vehicle_id TEXT,
        created_at TEXT NOT NULL DEFAULT '',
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
      'daily_recap_id': 'r1',
      'vehicle_id': aerox.id,
      'tanggal': '2026-12-01',
      'liter': 2.5,
      'total_biaya': 25000.0,
      'odometer': 1700.0,
      'created_at': '2026-12-01T10:00:00Z',
    });
    await db.insert('fuel_fillings', {
      'id': 'f2',
      'daily_recap_id': 'r2',
      'vehicle_id': aerox.id,
      'tanggal': '2026-12-02',
      'liter': 2.0,
      'total_biaya': 20000.0,
      'odometer': 1790.0,
      'created_at': '2026-12-02T10:00:00Z',
    });

    // Jupiter Z: hanya 1 pengisian BBM -> efisiensi harus null ('-')
    await db.insert('fuel_fillings', {
      'id': 'f3',
      'daily_recap_id': 'r3',
      'vehicle_id': jupiter.id,
      'tanggal': '2026-12-02',
      'liter': 1.5,
      'total_biaya': 15000.0,
      'odometer': 74912.0,
      'created_at': '2026-12-02T11:00:00Z',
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
    expect(csv, contains('Tanggal,Kendaraan,Odometer Akhir,Odo Isi BBM'));
    expect(csv, contains('2026-12-02,Aerox,1740.0,-'));
  });

  test('Poin S: Odo isi BBM muncul di laporan harian kendaraan dan aman saat odometer null',
      () async {
    final aerox = Vehicle.create(name: 'Aerox', odoInitial: 1800);
    await ledgerService.saveVehicle(aerox);

    await db.insert('fuel_fillings', {
      'id': 'f-s1',
      'daily_recap_id': 'r-s1',
      'vehicle_id': aerox.id,
      'tanggal': '2026-11-30',
      'liter': 2.5,
      'total_biaya': 25000.0,
      'odometer': 1831.0,
      'created_at': '2026-11-30T09:00:00Z',
    });
    await db.insert('fuel_fillings', {
      'id': 'f-s2',
      'daily_recap_id': 'r-s2',
      'vehicle_id': aerox.id,
      'tanggal': '2026-12-02',
      'liter': 2.5,
      'total_biaya': 25000.0,
      'odometer': 1939.0,
      'created_at': '2026-12-02T09:00:00Z',
    });
    await db.insert('fuel_fillings', {
      'id': 'f-s3',
      'daily_recap_id': 'r-s3',
      'vehicle_id': aerox.id,
      'tanggal': '2026-12-03',
      'liter': 1.0,
      'total_biaya': 10000.0,
      'odometer': null,
      'created_at': '2026-12-03T09:00:00Z',
    });

    final report = await reportService.getVehicleDailyReport(
      DateTime(2026, 11, 30),
      DateTime(2026, 12, 3),
      vehicleId: aerox.id,
    );

    expect(report.rows.length, 3);
    final dec2 = report.rows.firstWhere((r) => r.tanggal == DateTime(2026, 12, 2));
    expect(dec2.fuelOdometer, 1939.0);
    expect(dec2.fuelCost, 25000);

    final dec3 = report.rows.firstWhere((r) => r.tanggal == DateTime(2026, 12, 3));
    expect(dec3.fuelOdometer, isNull);

    final csv = report.toCsv();
    expect(csv, contains('2026-12-02,Aerox,-,1939.0'));
    expect(csv, contains('2026-12-03,Aerox,-,-'));
  });
}
