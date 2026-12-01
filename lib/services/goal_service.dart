import 'package:uuid/uuid.dart';
import '../models/goal.dart';
import 'local_db.dart';
import 'sync_service.dart';

class GoalService {
  Future<List<Goal>> getGoals({bool activeOnly = false}) async {
    final db = await LocalDb.instance.database;
    final where = activeOnly
        ? "deleted_at IS NULL AND status = 'active'"
        : 'deleted_at IS NULL';
    final rows = await db.query('goals', where: where, orderBy: 'created_at DESC');

    final result = <Goal>[];
    for (final r in rows) {
      final goalId = r['id'] as String;
      // Ambil linked accounts
      final linkedRows = await db.query(
        'goal_accounts',
        columns: ['account_id'],
        where: 'goal_id = ?',
        whereArgs: [goalId],
      );
      final linkedIds = linkedRows.map((e) => e['account_id'] as String).toList();

      // Hitung progres murni dari saldo ledger akun tertaut dikurangi baseline start_amount (AGY_RULES_goals.md)
      final startAmount = (r['start_amount'] as num?)?.toInt() ?? 0;
      int currentAmount = 0;
      if (linkedIds.isNotEmpty) {
        final placeholders = List.filled(linkedIds.length, '?').join(',');
        final balanceRows = await db.rawQuery('''
          SELECT SUM(balance) as total_bal 
          FROM v_account_balance 
          WHERE account_id IN ($placeholders)
        ''', linkedIds);
        final rawBalance = (balanceRows.first['total_bal'] as num?)?.toInt() ?? 0;
        final netProgress = rawBalance - startAmount;
        currentAmount = netProgress > 0 ? netProgress : 0;
      }

      result.add(Goal.fromMap(r, linked: linkedIds, current: currentAmount));
    }
    return result;
  }

  Future<void> saveGoal(Goal goal, List<String> linkedAccountIds) async {
    final db = await LocalDb.instance.database;
    final now = DateTime.now().toIso8601String();
    final data = goal.toMap()
      ..['updated_at'] = now
      ..['is_synced'] = 0;

    await db.transaction((txn) async {
      final existing = await txn.query('goals', where: 'id = ?', whereArgs: [goal.id]);
      if (existing.isEmpty) {
        await txn.insert('goals', data);
      } else {
        await txn.update('goals', data, where: 'id = ?', whereArgs: [goal.id]);
      }

      // Update linked accounts tanpa mengganti ID yang sudah tertaut dan antrekan yang dicabut
      final existingLinks = await txn.query(
        'goal_accounts',
        where: 'goal_id = ?',
        whereArgs: [goal.id],
      );
      final targetSet = linkedAccountIds.toSet();
      final existingAccIds = <String>{};

      for (final row in existingLinks) {
        final linkId = row['id'] as String;
        final accId = row['account_id'] as String;
        if (!targetSet.contains(accId)) {
          await txn.delete('goal_accounts', where: 'id = ?', whereArgs: [linkId]);
          await txn.insert('pending_deletions', {
            'table_name': 'goal_accounts',
            'record_id': linkId,
          });
        } else {
          existingAccIds.add(accId);
        }
      }

      const uuid = Uuid();
      for (final accId in targetSet) {
        if (!existingAccIds.contains(accId)) {
          await txn.insert('goal_accounts', {
            'id': uuid.v4(),
            'goal_id': goal.id,
            'account_id': accId,
            'created_at': now,
            'is_synced': 0,
          });
        }
      }
    });

    Future.microtask(() => SyncService.sync());
  }

  Future<void> softDeleteGoal(String id) async {
    final db = await LocalDb.instance.database;
    final now = DateTime.now().toIso8601String();

    await db.transaction((txn) async {
      await txn.update(
        'goals',
        {
          'deleted_at': now,
          'updated_at': now,
          'is_synced': 0,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
    });

    Future.microtask(() => SyncService.sync());
  }
}
