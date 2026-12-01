import 'dart:convert';
import 'package:sqflite/sqflite.dart';
import 'local_db.dart';
import 'sync_service.dart';

/// Layanan ekspor cadangan lokal format JSON (Tahap 0.1).
/// Mengekspor seluruh tabel lokal secara utuh tanpa menghapus data apa pun.
class BackupService {
  static const List<String> backupTables = <String>[
    ...SyncService.syncOrder,
    'cash_audits',
    'pending_deletions',
    'sync_failures',
  ];

  static Future<Map<String, dynamic>> buildLocalBackupMap([
    Database? overrideDb,
  ]) async {
    final db = overrideDb ?? await LocalDb.instance.database;
    final tablesData = <String, List<Map<String, dynamic>>>{};
    final counts = <String, int>{};

    for (final table in backupTables) {
      final exists = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name=?",
        [table],
      );
      if (exists.isEmpty) {
        tablesData[table] = <Map<String, dynamic>>[];
        counts[table] = 0;
        continue;
      }
      final rows = await db.query(table);
      tablesData[table] = rows.map((r) => Map<String, dynamic>.from(r)).toList();
      counts[table] = rows.length;
    }

    return <String, dynamic>{
      'app': 'sf_daily',
      'exported_at': DateTime.now().toIso8601String(),
      'counts': counts,
      'tables': tablesData,
    };
  }

  static Future<String> exportLocalBackupJson([Database? overrideDb]) async {
    final map = await buildLocalBackupMap(overrideDb);
    return const JsonEncoder.withIndent('  ').convert(map);
  }
}
