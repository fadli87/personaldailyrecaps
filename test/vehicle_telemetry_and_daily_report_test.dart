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

    // Aerox: hanya 2 pengisian & 90 km (< 3 isian & < 200 km) -> "Data belum cukup" (null)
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

    // Jupiter Z: hanya 1 pengisian BBM -> efisiensi harus null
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
    expect(aeroxTel.efficiencyKmPerLiter, isNull); // < 3 isian & < 200 km
    expect(jupTel.distanceKm, 30.0);
    expect(jupTel.efficiencyKmPerLiter, isNull);
    expect(jupTel.isInefficient, isFalse);
  });

  test('Poin V: jendela Aerox 7-13 Des menghasilkan 368 km, 12.15 L, ~30.3 km/L & tidak boros',
      () async {
    final aerox = Vehicle.create(name: 'Aerox', odoInitial: 1831);
    await ledgerService.saveVehicle(aerox);

    // Riwayat awal + jangkar 5 Des (2194 km)
    await db.insert('fuel_fillings', {
      'id': 'fv0',
      'daily_recap_id': 'rv0',
      'vehicle_id': aerox.id,
      'tanggal': '2026-11-30',
      'liter': 3.0,
      'total_biaya': 30000.0,
      'odometer': 1831.0,
      'created_at': '2026-11-30T10:00:00Z',
    });
    await db.insert('fuel_fillings', {
      'id': 'fv1',
      'daily_recap_id': 'rv1',
      'vehicle_id': aerox.id,
      'tanggal': '2026-12-05',
      'liter': 9.0,
      'total_biaya': 90000.0,
      'odometer': 2194.0,
      'created_at': '2026-12-05T10:00:00Z',
    });
    // 3 isian di dalam jendela 7-13 Des (total 12.15 L, akhir 2562 km)
    await db.insert('fuel_fillings', {
      'id': 'fv2',
      'daily_recap_id': 'rv2',
      'vehicle_id': aerox.id,
      'tanggal': '2026-12-08',
      'liter': 4.0,
      'total_biaya': 40000.0,
      'odometer': 2310.0,
      'created_at': '2026-12-08T10:00:00Z',
    });
    await db.insert('fuel_fillings', {
      'id': 'fv3',
      'daily_recap_id': 'rv3',
      'vehicle_id': aerox.id,
      'tanggal': '2026-12-10',
      'liter': 4.0,
      'total_biaya': 40000.0,
      'odometer': 2430.0,
      'created_at': '2026-12-10T10:00:00Z',
    });
    await db.insert('fuel_fillings', {
      'id': 'fv4',
      'daily_recap_id': 'rv4',
      'vehicle_id': aerox.id,
      'tanggal': '2026-12-13',
      'liter': 4.15,
      'total_biaya': 41500.0,
      'odometer': 2562.0,
      'created_at': '2026-12-13T10:00:00Z',
    });

    final list = await reportService.getPerVehicleTelemetry(
      DateTime(2026, 12, 7),
      DateTime(2026, 12, 13),
    );
    expect(list.length, 1);
    final aeroxTel = list.first;
    expect(aeroxTel.distanceKm, closeTo(368.0, 0.01));
    expect(aeroxTel.fuelLiters, closeTo(12.15, 0.01));
    expect(aeroxTel.efficiencyKmPerLiter, closeTo(30.288, 0.1));
    expect(aeroxTel.isInefficient, isFalse);
  });

  test('Poin W: selisih jam isi BBM vs log yang monoton nol anomali; odo BBM < log sebelumnya memicu anomali',
      () async {
    final aerox = Vehicle.create(name: 'Aerox', odoInitial: 2100);
    await ledgerService.saveVehicle(aerox);

    await ledgerService.saveVehicleLog(VehicleLog.create(
      vehicleId: aerox.id,
      tanggal: DateTime(2026, 12, 4),
      odoEnd: 2158,
      kmPribadi: 58,
    ));
    await ledgerService.saveVehicleLog(VehicleLog.create(
      vehicleId: aerox.id,
      tanggal: DateTime(2026, 12, 5),
      odoEnd: 2170, // log siang 2170, isi BBM sore 2194 -> tetap monoton sebelum log besok 2206!
      kmPribadi: 12,
    ));
    await ledgerService.saveVehicleLog(VehicleLog.create(
      vehicleId: aerox.id,
      tanggal: DateTime(2026, 12, 6),
      odoEnd: 2206,
      kmPribadi: 36,
    ));

    await db.insert('fuel_fillings', {
      'id': 'fw1',
      'daily_recap_id': 'rw1',
      'vehicle_id': aerox.id,
      'tanggal': '2026-12-05',
      'liter': 2.5,
      'total_biaya': 25000.0,
      'odometer': 2194.0,
      'created_at': '2026-12-05T18:00:00Z',
    });

    final cleanReport = await reportService.getVehicleDailyReport(
      DateTime(2026, 12, 4),
      DateTime(2026, 12, 6),
      vehicleId: aerox.id,
    );
    expect(cleanReport.rows.every((r) => !r.hasAnomaly), isTrue);
    expect(cleanReport.toCsv(), isNot(contains('Biaya/Km (Rp)')));

    // Tambah isi BBM tidak monoton (odo 2180 < log sebelumnya 2206) -> 1 anomali
    await db.insert('fuel_fillings', {
      'id': 'fw2',
      'daily_recap_id': 'rw2',
      'vehicle_id': aerox.id,
      'tanggal': '2026-12-07',
      'liter': 2.0,
      'total_biaya': 20000.0,
      'odometer': 2180.0,
      'created_at': '2026-12-07T10:00:00Z',
    });

    final anomalyReport = await reportService.getVehicleDailyReport(
      DateTime(2026, 12, 4),
      DateTime(2026, 12, 7),
      vehicleId: aerox.id,
    );
    final dec7 = anomalyReport.rows.firstWhere((r) => r.tanggal == DateTime(2026, 12, 7));
    expect(dec7.hasAnomaly, isTrue);
    expect(dec7.hasInfo, isTrue);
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
