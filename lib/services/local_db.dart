import 'dart:io' show Platform;
import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import 'ledger_schema.dart';

class LocalDb {
  static final LocalDb instance = LocalDb._();
  LocalDb._();

  Database? _db;

  @visibleForTesting
  static void setMockDatabase(Database? db) {
    instance._db = db;
  }

  static const String _fuelFillingsDdl = '''
    CREATE TABLE IF NOT EXISTS fuel_fillings (
      id TEXT PRIMARY KEY,
      daily_recap_id TEXT NOT NULL,
      tanggal TEXT NOT NULL,
      liter REAL NOT NULL,
      harga_per_liter REAL NOT NULL DEFAULT 0,
      total_biaya REAL NOT NULL DEFAULT 0,
      odometer REAL,
      catatan TEXT,
      vehicle_id TEXT,
      created_at TEXT NOT NULL,
      is_synced INTEGER NOT NULL DEFAULT 0
    )
  ''';

  static Future<void> _createFuelFillings(Database db) async {
    await db.execute(_fuelFillingsDdl);
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_fuel_fillings_recap ON fuel_fillings(daily_recap_id)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_fuel_fillings_tanggal ON fuel_fillings(tanggal)');
  }

  static Future<void> _ensureAccountsKindAllowsInvestasi(Database db) async {
    final rows = await db.rawQuery(
      "SELECT sql FROM sqlite_master WHERE type='table' AND name='accounts'",
    );
    if (rows.isEmpty) return;
    final ddl = (rows.first['sql'] as String?) ?? '';
    if (ddl.contains("'investasi'")) return;

    await db.transaction((txn) async {
      await txn.execute('''
        CREATE TABLE accounts_new (
          id TEXT PRIMARY KEY,
          name TEXT NOT NULL,
          kind TEXT NOT NULL CHECK (kind IN ('cash','bank','ewallet','aset','investasi')),
          wallet_key TEXT,
          asset_key TEXT,
          subtype TEXT,
          platform TEXT,
          quantity REAL,
          unit TEXT,
          opening_balance INTEGER NOT NULL DEFAULT 0,
          opening_date TEXT,
          opening_locked_at TEXT,
          is_active INTEGER NOT NULL DEFAULT 1,
          sort_order INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL,
          deleted_at TEXT,
          is_synced INTEGER NOT NULL DEFAULT 0
        )
      ''');
      await txn.execute('''
        INSERT INTO accounts_new (
          id, name, kind, wallet_key, asset_key, subtype, platform, quantity, unit,
          opening_balance, opening_date, opening_locked_at,
          is_active, sort_order, created_at, updated_at, deleted_at, is_synced
        )
        SELECT
          id, name, kind, wallet_key, asset_key, subtype, platform, quantity, unit,
          opening_balance, opening_date, opening_locked_at,
          is_active, sort_order, created_at, updated_at, deleted_at, is_synced
        FROM accounts
      ''');
      await txn.execute('DROP TABLE accounts');
      await txn.execute('ALTER TABLE accounts_new RENAME TO accounts');
    });
  }

  static Future<void> _addColumnIfMissing(
      Database db, String table, String column, String ddl) async {
    final info = await db.rawQuery('PRAGMA table_info($table)');
    final exists = info.any((r) => r['name'] == column);
    if (!exists) {
      await db.execute('ALTER TABLE $table ADD COLUMN $column $ddl');
    }
  }

  static Future<void> _seedDefaultWalletsIfEmpty(Database db) async {
    final now = DateTime.now().toIso8601String();
    final defaultWallets = [
      {'key': 'cash', 'name': 'Tunai', 'kind': 'cash', 'order': 1},
      {'key': 'bca_utama', 'name': 'BCA Utama', 'kind': 'bank', 'order': 2},
      {
        'key': 'bca_cadangan',
        'name': 'BCA Cadangan',
        'kind': 'bank',
        'order': 3
      },
      {
        'key': 'shopeefood',
        'name': 'ShopeeFood (ShopeePay)',
        'kind': 'ewallet',
        'order': 4
      },
      {
        'key': 'grab_kredit',
        'name': 'Grab Kredit',
        'kind': 'ewallet',
        'order': 5
      },
      {
        'key': 'grab_tunai',
        'name': 'Grab Tunai',
        'kind': 'ewallet',
        'order': 6
      },
      {
        'key': 'grab_ovo',
        'name': 'Grab OVO (OVO)',
        'kind': 'ewallet',
        'order': 7
      },
    ];

    for (final w in defaultWallets) {
      final key = w['key'] as String;
      // Periksa apakah sudah ada akun dengan wallet_key ini
      final existingKey = await db.query(
        'accounts',
        where: 'wallet_key = ? AND deleted_at IS NULL',
        whereArgs: [key],
      );
      if (existingKey.isNotEmpty) continue;

      // Coba match akun lama berdasarkan nama yang cocok untuk pasang wallet_key
      final existingName = await db.query(
        'accounts',
        where: "deleted_at IS NULL AND (wallet_key IS NULL OR wallet_key = '')",
      );
      String? matchedId;
      for (final acc in existingName) {
        final n = (acc['name'] as String).toLowerCase();
        if (key == 'cash' &&
            (n == 'tunai' || n == 'cash' || n.contains('tunai (cash)')) &&
            !n.contains('grab')) {
          matchedId = acc['id'] as String;
          break;
        } else if (key == 'bca_utama' &&
            n.contains('bca') &&
            !n.contains('cadangan')) {
          matchedId = acc['id'] as String;
          break;
        } else if (key == 'bca_cadangan' &&
            n.contains('bca') &&
            n.contains('cadangan')) {
          matchedId = acc['id'] as String;
          break;
        } else if (key == 'shopeefood' &&
            (n.contains('shopee') || n.contains('spay'))) {
          matchedId = acc['id'] as String;
          break;
        } else if (key == 'grab_kredit' && n.contains('grab kredit')) {
          matchedId = acc['id'] as String;
          break;
        } else if (key == 'grab_tunai' && n.contains('grab tunai')) {
          matchedId = acc['id'] as String;
          break;
        } else if (key == 'grab_ovo' &&
            (n.contains('ovo') || n.contains('grab ovo'))) {
          matchedId = acc['id'] as String;
          break;
        }
      }

      if (matchedId != null) {
        await db.update(
          'accounts',
          {'wallet_key': key, 'updated_at': now, 'is_synced': 0},
          where: 'id = ?',
          whereArgs: [matchedId],
        );
      }
    }
  }

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _init();
    return _db!;
  }

  Future<Database> _init() async {
    final docsDir = await getApplicationDocumentsDirectory();
    final dbPath = join(docsDir.path, 'sf_daily_recap.db');
    return await openDatabase(
      dbPath,
      version: 18,
      onOpen: (db) async {
        if (!kIsWeb && Platform.isWindows) {
          await db.rawQuery('PRAGMA journal_mode=WAL');
          await db.rawQuery('PRAGMA synchronous=NORMAL');
        }
        await _ensureDefensiveSchema(db);
      },
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE daily_recap (
            id TEXT PRIMARY KEY,
            tanggal TEXT UNIQUE,
            cash_awal REAL NOT NULL DEFAULT 0,
            saldo_awal_app REAL NOT NULL DEFAULT 0,
            saldo_awal_grab_kredit REAL NOT NULL DEFAULT 0,
            saldo_awal_grab_tunai REAL NOT NULL DEFAULT 0,
            saldo_awal_grab_ovo REAL NOT NULL DEFAULT 0,
            saldo_awal_mandiri REAL NOT NULL DEFAULT 0,
            saldo_awal_bca REAL NOT NULL DEFAULT 0,
            odo_start REAL NOT NULL DEFAULT 0,
            odo_end REAL NOT NULL DEFAULT 0,
            fuel_price_per_liter REAL NOT NULL DEFAULT 10000,
            kml_parameter REAL NOT NULL DEFAULT 45.5,
            status TEXT NOT NULL DEFAULT 'open',
            saldo_akhir_app_aktual REAL NOT NULL DEFAULT 0,
            saldo_akhir_grab_kredit_aktual REAL NOT NULL DEFAULT 0,
            saldo_akhir_grab_tunai_aktual REAL NOT NULL DEFAULT 0,
            saldo_akhir_grab_ovo_aktual REAL NOT NULL DEFAULT 0,
            saldo_akhir_mandiri_aktual REAL NOT NULL DEFAULT 0,
            saldo_akhir_bca_aktual REAL NOT NULL DEFAULT 0,
            catatan TEXT,
            created_at TEXT,
            updated_at TEXT,
            is_synced INTEGER NOT NULL DEFAULT 0
          )
        ''');

        await db.execute('''
          CREATE TABLE daily_order (
            id TEXT PRIMARY KEY,
            daily_recap_id TEXT NOT NULL,
            urutan INTEGER NOT NULL,
            platform TEXT,
            keterangan TEXT,
            income REAL NOT NULL DEFAULT 0,
            deduct_cash_app REAL NOT NULL DEFAULT 0,
            cust_pay REAL NOT NULL DEFAULT 0,
            cust_change REAL NOT NULL DEFAULT 0,
            saldo_top_up REAL NOT NULL DEFAULT 0,
            expense REAL NOT NULL DEFAULT 0,
            is_fuel_expense INTEGER NOT NULL DEFAULT 0,
            wallet_type TEXT NOT NULL DEFAULT 'shopeefood',
            topup_source TEXT NOT NULL DEFAULT 'cash',
            remark TEXT,
            odometer REAL,
            created_at TEXT,
            is_synced INTEGER NOT NULL DEFAULT 0
          )
        ''');

        await db.execute('''
          CREATE TABLE petty_cash_item (
            id TEXT PRIMARY KEY,
            daily_recap_id TEXT NOT NULL,
            denom TEXT NOT NULL,
            qty INTEGER NOT NULL DEFAULT 0,
            is_synced INTEGER NOT NULL DEFAULT 0,
            UNIQUE(daily_recap_id, denom)
          )
        ''');

        await db.execute('''
          CREATE TABLE daily_extra (
            daily_recap_id TEXT PRIMARY KEY,
            tip REAL NOT NULL DEFAULT 0,
            insentif REAL NOT NULL DEFAULT 0,
            tip_wallet_type TEXT,
            insentif_wallet_type TEXT,
            is_synced INTEGER NOT NULL DEFAULT 0
          )
        ''');

        await db.execute('''
          CREATE TABLE pending_deletions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            table_name TEXT NOT NULL,
            record_id TEXT NOT NULL
          )
        ''');

        await _createFuelFillings(db);
        for (final s in ledgerSchemaStatements) {
          await db.execute(s);
        }

        await _createSummaryView(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
              'ALTER TABLE daily_recap ADD COLUMN odo_start REAL NOT NULL DEFAULT 0');
          await db.execute(
              'ALTER TABLE daily_recap ADD COLUMN odo_end REAL NOT NULL DEFAULT 0');
          await db.execute(
              'ALTER TABLE daily_recap ADD COLUMN fuel_price_per_liter REAL NOT NULL DEFAULT 10000');
          await db.execute(
              'ALTER TABLE daily_recap ADD COLUMN kml_parameter REAL NOT NULL DEFAULT 45.5');
          await db.execute(
              'ALTER TABLE daily_order ADD COLUMN is_fuel_expense INTEGER NOT NULL DEFAULT 0');
        }

        if (oldVersion < 3) {
          await db.execute(
              "ALTER TABLE daily_recap ADD COLUMN status TEXT NOT NULL DEFAULT 'open'");
          await db.execute(
              "ALTER TABLE daily_recap ADD COLUMN saldo_akhir_app_aktual REAL NOT NULL DEFAULT 0");
        }

        if (oldVersion < 4) {
          await db.execute(
              'ALTER TABLE daily_recap ADD COLUMN saldo_awal_grab_kredit REAL NOT NULL DEFAULT 0');
          await db.execute(
              'ALTER TABLE daily_recap ADD COLUMN saldo_awal_grab_tunai REAL NOT NULL DEFAULT 0');
          await db.execute(
              'ALTER TABLE daily_recap ADD COLUMN saldo_awal_grab_ovo REAL NOT NULL DEFAULT 0');
          await db.execute(
              'ALTER TABLE daily_recap ADD COLUMN saldo_akhir_grab_kredit_aktual REAL NOT NULL DEFAULT 0');
          await db.execute(
              'ALTER TABLE daily_recap ADD COLUMN saldo_akhir_grab_tunai_aktual REAL NOT NULL DEFAULT 0');
          await db.execute(
              'ALTER TABLE daily_recap ADD COLUMN saldo_akhir_grab_ovo_aktual REAL NOT NULL DEFAULT 0');
          await db.execute(
              "ALTER TABLE daily_order ADD COLUMN wallet_type TEXT NOT NULL DEFAULT 'shopeefood'");
        }

        if (oldVersion < 5) {
          await db.execute(
              'ALTER TABLE daily_recap ADD COLUMN saldo_awal_mandiri REAL NOT NULL DEFAULT 0');
          await db.execute(
              'ALTER TABLE daily_recap ADD COLUMN saldo_awal_bca REAL NOT NULL DEFAULT 0');
          await db.execute(
              'ALTER TABLE daily_recap ADD COLUMN saldo_akhir_mandiri_aktual REAL NOT NULL DEFAULT 0');
          await db.execute(
              'ALTER TABLE daily_recap ADD COLUMN saldo_akhir_bca_aktual REAL NOT NULL DEFAULT 0');
        }

        if (oldVersion < 6) {
          await db.execute(
              "ALTER TABLE daily_order ADD COLUMN topup_source TEXT NOT NULL DEFAULT 'cash'");
        }

        if (oldVersion < 7) {
          await db.execute("ALTER TABLE daily_order ADD COLUMN odometer REAL");
        }

        if (oldVersion < 8) {
          // No table structure changes needed, view will be re-created below
        }

        if (oldVersion < 9) {
          await db.execute(
              "ALTER TABLE daily_extra ADD COLUMN tip_wallet_type TEXT");
          await db.execute(
              "ALTER TABLE daily_extra ADD COLUMN insentif_wallet_type TEXT");
        }

        if (oldVersion < 10) {
          // Tabel untuk mencatat pengisian BBM (Fuel Fillings)
          await db.execute('''
            CREATE TABLE fuel_fillings (
              id TEXT PRIMARY KEY,
              daily_recap_id TEXT NOT NULL,
              tanggal TEXT NOT NULL,
              liter REAL NOT NULL,
              harga_per_liter REAL NOT NULL DEFAULT 0,
              total_biaya REAL NOT NULL DEFAULT 0,
              odometer REAL,
              catatan TEXT,
              created_at TEXT NOT NULL,
              is_synced INTEGER NOT NULL DEFAULT 0
            )
          ''');

          // Index untuk query cepat
          await db.execute(
              'CREATE INDEX IF NOT EXISTS idx_fuel_fillings_recap ON fuel_fillings(daily_recap_id)');
          await db.execute(
              'CREATE INDEX IF NOT EXISTS idx_fuel_fillings_tanggal ON fuel_fillings(tanggal)');
        }

        if (oldVersion < 11) {
          // Instalasi yang dibuat langsung di v10 lewat onCreate tidak punya fuel_fillings.
          await _createFuelFillings(db);
          await _addColumnIfMissing(db, 'fuel_fillings', 'vehicle_id', 'TEXT');
          for (final s in ledgerSchemaStatements) {
            await db.execute(s);
          }
        }

        if (oldVersion < 12) {
          await _addColumnIfMissing(db, 'accounts', 'wallet_key', 'TEXT');
          await _addColumnIfMissing(db, 'accounts', 'opening_date', 'TEXT');
          await _addColumnIfMissing(
              db, 'accounts', 'opening_locked_at', 'TEXT');
          await _addColumnIfMissing(db, 'transactions', 'source_type', 'TEXT');
          await _addColumnIfMissing(db, 'transactions', 'source_id', 'TEXT');
          await db.execute(
              'CREATE INDEX IF NOT EXISTS idx_transactions_source ON transactions(source_type, source_id)');

          // Re-create v_account_balance view to include wallet_key & opening_date filter
          await db.execute('DROP VIEW IF EXISTS v_account_balance');
          await db.execute('''
            CREATE VIEW v_account_balance AS
            WITH mv AS (
              SELECT t.account_id AS acc, CASE t.kind WHEN 'income' THEN t.amount ELSE -t.amount END AS delta
                FROM transactions t
                JOIN accounts a ON a.id = t.account_id
                WHERE t.deleted_at IS NULL AND t.status = 'cleared'
                  AND t.tanggal >= COALESCE(a.opening_date, '1970-01-01')
              UNION ALL
              SELECT t.to_account_id AS acc, t.amount AS delta
                FROM transactions t
                JOIN accounts a ON a.id = t.to_account_id
                WHERE t.deleted_at IS NULL AND t.status = 'cleared' AND t.kind = 'transfer'
                  AND t.tanggal >= COALESCE(a.opening_date, '1970-01-01')
            )
            SELECT a.id AS account_id, a.name, a.kind, a.wallet_key, a.opening_balance,
                   a.opening_date, a.opening_locked_at,
                   a.opening_balance + COALESCE(SUM(mv.delta), 0) AS balance
            FROM accounts a
            LEFT JOIN mv ON mv.acc = a.id
            WHERE a.deleted_at IS NULL
            GROUP BY a.id
          ''');
          // Seed/backfill akun standar ojol jika belum ada wallet_key
          await _seedDefaultWalletsIfEmpty(db);

          // Tabel PF Goals & Debts & Valuations
          await db.execute('''
            CREATE TABLE IF NOT EXISTS asset_valuations (
              id TEXT PRIMARY KEY,
              account_id TEXT NOT NULL,
              date TEXT NOT NULL,
              value INTEGER NOT NULL DEFAULT 0,
              quantity REAL,
              unit_price INTEGER,
              note TEXT,
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL,
              deleted_at TEXT,
              is_synced INTEGER NOT NULL DEFAULT 0
            )
          ''');

          await db.execute('''
            CREATE TABLE IF NOT EXISTS goals (
              id TEXT PRIMARY KEY,
              name TEXT NOT NULL,
              type TEXT NOT NULL,
              target_amount INTEGER,
              target_months INTEGER,
              target_quantity REAL,
              start_amount INTEGER NOT NULL DEFAULT 0,
              start_date TEXT NOT NULL,
              target_date TEXT,
              icon TEXT,
              color TEXT,
              show_on_home INTEGER NOT NULL DEFAULT 0,
              status TEXT NOT NULL DEFAULT 'active',
              achieved_at TEXT,
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL,
              deleted_at TEXT,
              is_synced INTEGER NOT NULL DEFAULT 0
            )
          ''');

          await db.execute('''
            CREATE TABLE IF NOT EXISTS goal_accounts (
              id TEXT PRIMARY KEY,
              goal_id TEXT NOT NULL,
              account_id TEXT NOT NULL,
              created_at TEXT NOT NULL
            )
          ''');

          await db.execute('''
            CREATE TABLE IF NOT EXISTS debts (
              id TEXT PRIMARY KEY,
              name TEXT NOT NULL,
              kind TEXT NOT NULL,
              creditor TEXT,
              total_owed INTEGER NOT NULL,
              installment_amount INTEGER,
              tenor_months INTEGER,
              due_day INTEGER,
              interest_note TEXT,
              start_date TEXT NOT NULL,
              status TEXT NOT NULL DEFAULT 'active',
              note TEXT,
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL,
              deleted_at TEXT,
              is_synced INTEGER NOT NULL DEFAULT 0
            )
          ''');

          await db.execute('''
            CREATE TABLE IF NOT EXISTS debt_entries (
              id TEXT PRIMARY KEY,
              debt_id TEXT NOT NULL,
              entry_type TEXT NOT NULL,
              amount INTEGER NOT NULL,
              direction INTEGER NOT NULL DEFAULT 1,
              entry_date TEXT NOT NULL,
              transaction_id TEXT,
              note TEXT,
              created_at TEXT NOT NULL,
              updated_at TEXT NOT NULL,
              deleted_at TEXT,
              is_synced INTEGER NOT NULL DEFAULT 0
            )
          ''');
        }

        // Selalu re-create view di onUpgrade untuk memastikan rumus terbaru terpakai
        await db.execute('DROP VIEW IF EXISTS daily_recap_summary');
        await _createSummaryView(db);
      },
    );
  }

  static final RegExp _uuidRegex = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  static bool isValidUuid(String value) => _uuidRegex.hasMatch(value);

  @visibleForTesting
  static Future<void> ensureSchemaForTesting(Database db) async {
    await _ensureDefensiveSchema(db);
  }

  static Future<void> _ensureDefensiveSchema(Database db) async {
    // 0. Tabel pelacakan kegagalan sinkronisasi lokal (tidak dikirim ke Supabase)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS sync_failures (
        table_name TEXT NOT NULL,
        record_id TEXT NOT NULL,
        error_code TEXT,
        error_message TEXT NOT NULL,
        attempts INTEGER NOT NULL DEFAULT 1,
        updated_at TEXT NOT NULL,
        PRIMARY KEY (table_name, record_id)
      )
    ''');

    // 1. Kolom baru di accounts & transactions
    await _addColumnIfMissing(db, 'accounts', 'wallet_key', 'TEXT');
    await _addColumnIfMissing(db, 'accounts', 'asset_key', 'TEXT');
    await _addColumnIfMissing(db, 'accounts', 'subtype', 'TEXT');
    await _addColumnIfMissing(db, 'accounts', 'platform', 'TEXT');
    await _addColumnIfMissing(db, 'accounts', 'quantity', 'REAL');
    await _addColumnIfMissing(db, 'accounts', 'unit', 'TEXT');
    await _addColumnIfMissing(db, 'accounts', 'opening_date', 'TEXT');
    await _addColumnIfMissing(db, 'accounts', 'opening_locked_at', 'TEXT');
    await _ensureAccountsKindAllowsInvestasi(db);
    await _addColumnIfMissing(db, 'transactions', 'source_type', 'TEXT');
    await _addColumnIfMissing(db, 'transactions', 'source_id', 'TEXT');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_transactions_source ON transactions(source_type, source_id)');

    // 2. View v_account_balance
    await db.execute('DROP VIEW IF EXISTS v_account_balance');
    await db.execute('''
      CREATE VIEW v_account_balance AS
      WITH mv AS (
        SELECT t.account_id AS acc, CASE t.kind WHEN 'income' THEN t.amount ELSE -t.amount END AS delta
          FROM transactions t
          JOIN accounts a ON a.id = t.account_id
          WHERE t.deleted_at IS NULL AND t.status = 'cleared'
            AND t.tanggal >= COALESCE(a.opening_date, '1970-01-01')
        UNION ALL
        SELECT t.to_account_id AS acc, t.amount AS delta
          FROM transactions t
          JOIN accounts a ON a.id = t.to_account_id
          WHERE t.deleted_at IS NULL AND t.status = 'cleared' AND t.kind = 'transfer'
            AND t.tanggal >= COALESCE(a.opening_date, '1970-01-01')
      )
      SELECT a.id AS account_id, a.name, a.kind, a.wallet_key, a.opening_balance,
             a.opening_date, a.opening_locked_at,
             a.opening_balance + COALESCE(SUM(mv.delta), 0) AS balance
      FROM accounts a
      LEFT JOIN mv ON mv.acc = a.id
      WHERE a.deleted_at IS NULL
      GROUP BY a.id
    ''');

    // 3. Tabel PF Goals & Debts & Valuations
    await db.execute('''
      CREATE TABLE IF NOT EXISTS asset_valuations (
        id TEXT PRIMARY KEY,
        account_id TEXT NOT NULL,
        date TEXT NOT NULL,
        value INTEGER NOT NULL DEFAULT 0,
        quantity REAL,
        unit_price INTEGER,
        note TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute(
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_asset_valuations_account_date ON asset_valuations(account_id, date)',
    );

    // 4. Tahap 6: Daily Task & Planner (tasks, task_completions, task_subitems)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS tasks (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        notes TEXT,
        category TEXT NOT NULL DEFAULT 'Pribadi',
        priority INTEGER NOT NULL DEFAULT 1,
        due_date TEXT NOT NULL,
        due_time TEXT,
        repeat_rule TEXT,
        remind_before_min INTEGER,
        status TEXT NOT NULL DEFAULT 'open',
        completed_at TEXT,
        linked_type TEXT,
        linked_id TEXT,
        sort_order INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_tasks_due_date ON tasks(due_date)',
    );

    await db.execute('''
      CREATE TABLE IF NOT EXISTS task_completions (
        id TEXT PRIMARY KEY,
        task_id TEXT NOT NULL,
        tanggal TEXT NOT NULL,
        completed_at TEXT NOT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        is_synced INTEGER NOT NULL DEFAULT 0,
        UNIQUE(task_id, tanggal)
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS task_subitems (
        id TEXT PRIMARY KEY,
        task_id TEXT NOT NULL,
        title TEXT NOT NULL,
        done INTEGER NOT NULL DEFAULT 0,
        sort_order INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS goals (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        type TEXT NOT NULL,
        target_amount INTEGER,
        target_months INTEGER,
        target_quantity REAL,
        start_amount INTEGER NOT NULL DEFAULT 0,
        start_date TEXT NOT NULL,
        target_date TEXT,
        icon TEXT,
        color TEXT,
        show_on_home INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'active',
        achieved_at TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS goal_accounts (
        id TEXT PRIMARY KEY,
        goal_id TEXT NOT NULL,
        account_id TEXT NOT NULL,
        created_at TEXT NOT NULL,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await _addColumnIfMissing(
        db, 'goal_accounts', 'is_synced', 'INTEGER NOT NULL DEFAULT 0');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS debts (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        kind TEXT NOT NULL,
        creditor TEXT,
        total_owed INTEGER NOT NULL,
        installment_amount INTEGER,
        tenor_months INTEGER,
        due_day INTEGER,
        interest_note TEXT,
        start_date TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'active',
        note TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS debt_entries (
        id TEXT PRIMARY KEY,
        debt_id TEXT NOT NULL,
        entry_type TEXT NOT NULL,
        amount INTEGER NOT NULL,
        direction INTEGER NOT NULL DEFAULT 1,
        entry_date TEXT NOT NULL,
        transaction_id TEXT,
        note TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');

    // 4. Tabel Audit Kas (Keputusan Pemilik 1 Des 2026 malam)
    await db.execute('''
      CREATE TABLE IF NOT EXISTS cash_audits (
        id TEXT PRIMARY KEY,
        tanggal TEXT NOT NULL,
        physical_total INTEGER NOT NULL CHECK (physical_total >= 0),
        ledger_total INTEGER NOT NULL,
        diff INTEGER NOT NULL,
        status TEXT NOT NULL CHECK (status IN ('matched', 'adjusted')),
        transaction_id TEXT,
        denominations_json TEXT,
        note TEXT,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        deleted_at TEXT,
        is_synced INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_cash_audits_tanggal ON cash_audits(tanggal DESC)');

    await _fixNonUuidGoalIds(db);
    await _seedDefaultWalletsIfEmpty(db);
    await _seedDefaultGoalIfEmpty(db);
  }

  /// Memperbaiki ID non-UUID lama (mis. 'goal_cb150r_default') agar valid terhadap tipe uuid Postgres.
  static Future<void> _fixNonUuidGoalIds(Database db) async {
    const uuid = Uuid();
    final now = DateTime.now().toIso8601String();

    final goals = await db.query('goals');
    for (final g in goals) {
      final oldId = g['id'] as String;
      if (!isValidUuid(oldId)) {
        final newId = uuid.v4();
        final newGoal = Map<String, dynamic>.from(g)
          ..['id'] = newId
          ..['updated_at'] = now
          ..['is_synced'] = 0;
        await db.transaction((txn) async {
          await txn.insert('goals', newGoal);
          await txn.update(
            'goal_accounts',
            {'goal_id': newId, 'is_synced': 0},
            where: 'goal_id = ?',
            whereArgs: [oldId],
          );
          await txn.delete('goals', where: 'id = ?', whereArgs: [oldId]);
        });
      }
    }

    final links = await db.query('goal_accounts');
    for (final l in links) {
      final oldId = l['id'] as String;
      if (!isValidUuid(oldId)) {
        final newId = uuid.v4();
        final newLink = Map<String, dynamic>.from(l)
          ..['id'] = newId
          ..['is_synced'] = 0;
        await db.transaction((txn) async {
          await txn.insert('goal_accounts', newLink);
          await txn
              .delete('goal_accounts', where: 'id = ?', whereArgs: [oldId]);
        });
      }
    }
  }

  static Future<void> _seedDefaultGoalIfEmpty(Database db) async {
    final existing = await db.query('goals', where: 'deleted_at IS NULL');
    if (existing.isEmpty) {
      const uuid = Uuid();
      final now = DateTime.now().toIso8601String();
      final goalId = uuid.v4();
      await db.insert('goals', {
        'id': goalId,
        'name': 'Ambil Motor CB150R',
        'type': 'savings',
        'target_amount': 5000000,
        'start_amount': 0,
        'start_date': now.split('T').first,
        'target_date': '2027-02-28',
        'icon': 'motorcycle',
        'color': '#059669',
        'show_on_home': 1,
        'status': 'active',
        'created_at': now,
        'updated_at': now,
        'is_synced': 0,
      });

      final accounts = await db.query('accounts', where: 'deleted_at IS NULL');
      for (final a in accounts) {
        final accId = a['id'] as String;
        final wKey = a['wallet_key'] as String?;
        if (wKey == 'bca_utama' || wKey == 'cash' || wKey == 'bca_cadangan') {
          await db.insert('goal_accounts', {
            'id': uuid.v4(),
            'goal_id': goalId,
            'account_id': accId,
            'created_at': now,
            'is_synced': 0,
          });
        }
      }
    }
  }

  static Future<void> _createSummaryView(Database db) async {
    await db.execute('''
      CREATE VIEW daily_recap_summary AS
      SELECT
        dr.id,
        dr.tanggal,
        dr.cash_awal,
        dr.saldo_awal_app,
        dr.saldo_awal_grab_kredit,
        dr.saldo_awal_grab_tunai,
        dr.saldo_awal_grab_ovo,
        dr.saldo_awal_mandiri,
        dr.saldo_awal_bca,
        dr.odo_start,
        dr.odo_end,
        dr.fuel_price_per_liter,
        dr.kml_parameter,
        dr.status,
        dr.saldo_akhir_app_aktual,
        dr.saldo_akhir_grab_kredit_aktual,
        dr.saldo_akhir_grab_tunai_aktual,
        dr.saldo_akhir_grab_ovo_aktual,
        dr.saldo_akhir_mandiri_aktual,
        dr.saldo_akhir_bca_aktual,
        COALESCE(o.total_income, 0) AS total_income,
        COALESCE(o.total_deduct_cash_app, 0) AS total_deduct_cash_app,
        COALESCE(o.total_cust_pay, 0) AS total_cust_pay,
        COALESCE(o.total_cust_change, 0) AS total_cust_change,
        COALESCE(o.total_saldo_top_up, 0) AS total_saldo_top_up,
        COALESCE(o.total_expense, 0) AS total_expense,
        COALESCE(pc.grand_total, 0) AS petty_cash_total,
        COALESCE(de.tip, 0) AS tip,
        COALESCE(de.insentif, 0) AS insentif,
        de.tip_wallet_type,
        de.insentif_wallet_type,
        -- Saldo akhir buku per wallet (Top Up dikurangi dari source wallet dan ditambah ke target wallet)
        dr.saldo_awal_app + COALESCE(o.inc_sf, 0) - COALESCE(o.exp_sf, 0) - COALESCE(o.ded_sf, 0) + COALESCE(o.top_sf, 0) - COALESCE(o.top_from_sf, 0) + (CASE WHEN de.tip_wallet_type = 'shopeefood' THEN de.tip ELSE 0 END) + (CASE WHEN de.insentif_wallet_type = 'shopeefood' THEN de.insentif ELSE 0 END) AS saldo_akhir_app,
        dr.saldo_awal_grab_kredit + COALESCE(o.inc_gk, 0) - COALESCE(o.exp_gk, 0) - COALESCE(o.ded_gk, 0) + COALESCE(o.top_gk, 0) - COALESCE(o.top_from_gk, 0) + (CASE WHEN de.tip_wallet_type = 'grab_kredit' THEN de.tip ELSE 0 END) + (CASE WHEN de.insentif_wallet_type = 'grab_kredit' THEN de.insentif ELSE 0 END) AS saldo_akhir_grab_kredit,
        dr.saldo_awal_grab_tunai + COALESCE(o.inc_gt, 0) - COALESCE(o.exp_gt, 0) - COALESCE(o.ded_gt, 0) + COALESCE(o.top_gt, 0) - COALESCE(o.top_from_gt, 0) + (CASE WHEN de.tip_wallet_type = 'grab_tunai' THEN de.tip ELSE 0 END) + (CASE WHEN de.insentif_wallet_type = 'grab_tunai' THEN de.insentif ELSE 0 END) AS saldo_akhir_grab_tunai,
        dr.saldo_awal_grab_ovo + COALESCE(o.inc_go, 0) - COALESCE(o.exp_go, 0) - COALESCE(o.ded_go, 0) + COALESCE(o.top_go, 0) - COALESCE(o.top_from_go, 0) + (CASE WHEN de.tip_wallet_type = 'grab_ovo' THEN de.tip ELSE 0 END) + (CASE WHEN de.insentif_wallet_type = 'grab_ovo' THEN de.insentif ELSE 0 END) AS saldo_akhir_grab_ovo,
        dr.saldo_awal_mandiri + COALESCE(o.inc_mandiri, 0) - COALESCE(o.exp_mandiri, 0) - COALESCE(o.ded_mandiri, 0) + COALESCE(o.top_mandiri, 0) - COALESCE(o.top_from_mandiri, 0) + (CASE WHEN de.tip_wallet_type = 'mandiri' THEN de.tip ELSE 0 END) + (CASE WHEN de.insentif_wallet_type = 'mandiri' THEN de.insentif ELSE 0 END) AS saldo_akhir_mandiri,
        dr.saldo_awal_bca + COALESCE(o.inc_bca, 0) - COALESCE(o.exp_bca, 0) - COALESCE(o.ded_bca, 0) + COALESCE(o.top_bca, 0) - COALESCE(o.top_from_bca, 0) + (CASE WHEN de.tip_wallet_type = 'bca' THEN de.tip ELSE 0 END) + (CASE WHEN de.insentif_wallet_type = 'bca' THEN de.insentif ELSE 0 END) AS saldo_akhir_bca,
        -- Kas akhir buku (Tunai) - hanya dikurangi top-up yang bersumber dari Cash (Alfamart/Indomaret/Tunai)
        dr.cash_awal + COALESCE(o.total_cust_pay, 0) - COALESCE(o.total_cust_change, 0) - COALESCE(o.top_from_cash, 0) + COALESCE(o.inc_cash, 0) - COALESCE(o.exp_cash, 0) + (CASE WHEN de.tip_wallet_type = 'cash' THEN de.tip ELSE 0 END) + (CASE WHEN de.insentif_wallet_type = 'cash' THEN de.insentif ELSE 0 END) AS cash_akhir,
        -- Net earning global
        COALESCE(o.total_income, 0) - COALESCE(o.total_expense, 0) + COALESCE(de.tip, 0) + COALESCE(de.insentif, 0) AS net_earning,
        -- Telemetry
        (dr.odo_end - dr.odo_start) AS jarak_tempuh,
        COALESCE(f.total_fuel_expense, 0) AS total_fuel_expense,
        CASE WHEN dr.fuel_price_per_liter > 0
             THEN COALESCE(f.total_fuel_expense, 0) / dr.fuel_price_per_liter
             ELSE 0 END AS liter_masuk,
        CASE WHEN dr.kml_parameter > 0
             THEN (dr.odo_end - dr.odo_start) / dr.kml_parameter
             ELSE 0 END AS liter_terpakai,
        -- Discrepancies
        COALESCE(pc.grand_total, 0) - (dr.cash_awal + COALESCE(o.total_cust_pay, 0) - COALESCE(o.total_cust_change, 0) - COALESCE(o.top_from_cash, 0) + COALESCE(o.inc_cash, 0) - COALESCE(o.exp_cash, 0) + (CASE WHEN de.tip_wallet_type = 'cash' THEN de.tip ELSE 0 END) + (CASE WHEN de.insentif_wallet_type = 'cash' THEN de.insentif ELSE 0 END)) AS cash_discrepancy,
        dr.saldo_akhir_app_aktual - (dr.saldo_awal_app + COALESCE(o.inc_sf, 0) - COALESCE(o.exp_sf, 0) - COALESCE(o.ded_sf, 0) + COALESCE(o.top_sf, 0) - COALESCE(o.top_from_sf, 0) + (CASE WHEN de.tip_wallet_type = 'shopeefood' THEN de.tip ELSE 0 END) + (CASE WHEN de.insentif_wallet_type = 'shopeefood' THEN de.insentif ELSE 0 END)) AS app_discrepancy,
        dr.saldo_akhir_grab_kredit_aktual - (dr.saldo_awal_grab_kredit + COALESCE(o.inc_gk, 0) - COALESCE(o.exp_gk, 0) - COALESCE(o.ded_gk, 0) + COALESCE(o.top_gk, 0) - COALESCE(o.top_from_gk, 0) + (CASE WHEN de.tip_wallet_type = 'grab_kredit' THEN de.tip ELSE 0 END) + (CASE WHEN de.insentif_wallet_type = 'grab_kredit' THEN de.insentif ELSE 0 END)) AS grab_kredit_discrepancy,
        dr.saldo_akhir_grab_tunai_aktual - (dr.saldo_awal_grab_tunai + COALESCE(o.inc_gt, 0) - COALESCE(o.exp_gt, 0) - COALESCE(o.ded_gt, 0) + COALESCE(o.top_gt, 0) - COALESCE(o.top_from_gt, 0) + (CASE WHEN de.tip_wallet_type = 'grab_tunai' THEN de.tip ELSE 0 END) + (CASE WHEN de.insentif_wallet_type = 'grab_tunai' THEN de.insentif ELSE 0 END)) AS grab_tunai_discrepancy,
        dr.saldo_akhir_grab_ovo_aktual - (dr.saldo_awal_grab_ovo + COALESCE(o.inc_go, 0) - COALESCE(o.exp_go, 0) - COALESCE(o.ded_go, 0) + COALESCE(o.top_go, 0) - COALESCE(o.top_from_go, 0) + (CASE WHEN de.tip_wallet_type = 'grab_ovo' THEN de.tip ELSE 0 END) + (CASE WHEN de.insentif_wallet_type = 'grab_ovo' THEN de.insentif ELSE 0 END)) AS grab_ovo_discrepancy,
        dr.saldo_akhir_mandiri_aktual - (dr.saldo_awal_mandiri + COALESCE(o.inc_mandiri, 0) - COALESCE(o.exp_mandiri, 0) - COALESCE(o.ded_mandiri, 0) + COALESCE(o.top_mandiri, 0) - COALESCE(o.top_from_mandiri, 0) + (CASE WHEN de.tip_wallet_type = 'mandiri' THEN de.tip ELSE 0 END) + (CASE WHEN de.insentif_wallet_type = 'mandiri' THEN de.insentif ELSE 0 END)) AS mandiri_discrepancy,
        dr.saldo_akhir_bca_aktual - (dr.saldo_awal_bca + COALESCE(o.inc_bca, 0) - COALESCE(o.exp_bca, 0) - COALESCE(o.ded_bca, 0) + COALESCE(o.top_bca, 0) - COALESCE(o.top_from_bca, 0) + (CASE WHEN de.tip_wallet_type = 'bca' THEN de.tip ELSE 0 END) + (CASE WHEN de.insentif_wallet_type = 'bca' THEN de.insentif ELSE 0 END)) AS bca_discrepancy
      FROM daily_recap dr
      LEFT JOIN (
        SELECT
          daily_recap_id,
          SUM(income) AS total_income,
          SUM(deduct_cash_app) AS total_deduct_cash_app,
          SUM(cust_pay) AS total_cust_pay,
          SUM(cust_change) AS total_cust_change,
          SUM(saldo_top_up) AS total_saldo_top_up,
          SUM(expense) AS total_expense,
          -- cash
          SUM(CASE WHEN wallet_type = 'cash' THEN income ELSE 0 END) AS inc_cash,
          SUM(CASE WHEN wallet_type = 'cash' THEN expense ELSE 0 END) AS exp_cash,
          -- shopeefood
          SUM(CASE WHEN wallet_type = 'shopeefood' THEN income ELSE 0 END) AS inc_sf,
          SUM(CASE WHEN wallet_type = 'shopeefood' THEN expense ELSE 0 END) AS exp_sf,
          SUM(CASE WHEN wallet_type = 'shopeefood' THEN deduct_cash_app ELSE 0 END) AS ded_sf,
          SUM(CASE WHEN wallet_type = 'shopeefood' THEN saldo_top_up ELSE 0 END) AS top_sf,
          -- grab_kredit
          SUM(CASE WHEN wallet_type = 'grab_kredit' THEN income ELSE 0 END) AS inc_gk,
          SUM(CASE WHEN wallet_type = 'grab_kredit' THEN expense ELSE 0 END) AS exp_gk,
          SUM(CASE WHEN wallet_type = 'grab_kredit' THEN deduct_cash_app ELSE 0 END) AS ded_gk,
          SUM(CASE WHEN wallet_type = 'grab_kredit' THEN saldo_top_up ELSE 0 END) AS top_gk,
          -- grab_tunai
          SUM(CASE WHEN wallet_type = 'grab_tunai' THEN income ELSE 0 END) AS inc_gt,
          SUM(CASE WHEN wallet_type = 'grab_tunai' THEN expense ELSE 0 END) AS exp_gt,
          SUM(CASE WHEN wallet_type = 'grab_tunai' THEN deduct_cash_app ELSE 0 END) AS ded_gt,
          SUM(CASE WHEN wallet_type = 'grab_tunai' THEN saldo_top_up ELSE 0 END) AS top_gt,
          -- grab_ovo
          SUM(CASE WHEN wallet_type = 'grab_ovo' THEN income ELSE 0 END) AS inc_go,
          SUM(CASE WHEN wallet_type = 'grab_ovo' THEN expense ELSE 0 END) AS exp_go,
          SUM(CASE WHEN wallet_type = 'grab_ovo' THEN deduct_cash_app ELSE 0 END) AS ded_go,
          SUM(CASE WHEN wallet_type = 'grab_ovo' THEN saldo_top_up ELSE 0 END) AS top_go,
          -- mandiri
          SUM(CASE WHEN wallet_type = 'mandiri' THEN income ELSE 0 END) AS inc_mandiri,
          SUM(CASE WHEN wallet_type = 'mandiri' THEN expense ELSE 0 END) AS exp_mandiri,
          SUM(CASE WHEN wallet_type = 'mandiri' THEN deduct_cash_app ELSE 0 END) AS ded_mandiri,
          SUM(CASE WHEN wallet_type = 'mandiri' THEN saldo_top_up ELSE 0 END) AS top_mandiri,
          -- bca
          SUM(CASE WHEN wallet_type = 'bca' THEN income ELSE 0 END) AS inc_bca,
          SUM(CASE WHEN wallet_type = 'bca' THEN expense ELSE 0 END) AS exp_bca,
          SUM(CASE WHEN wallet_type = 'bca' THEN deduct_cash_app ELSE 0 END) AS ded_bca,
          SUM(CASE WHEN wallet_type = 'bca' THEN saldo_top_up ELSE 0 END) AS top_bca,
          -- top up sources
          SUM(CASE WHEN topup_source = 'cash' THEN saldo_top_up ELSE 0 END) AS top_from_cash,
          SUM(CASE WHEN topup_source = 'shopeefood' THEN saldo_top_up ELSE 0 END) AS top_from_sf,
          SUM(CASE WHEN topup_source = 'grab_kredit' THEN saldo_top_up ELSE 0 END) AS top_from_gk,
          SUM(CASE WHEN topup_source = 'grab_tunai' THEN saldo_top_up ELSE 0 END) AS top_from_gt,
          SUM(CASE WHEN topup_source = 'grab_ovo' THEN saldo_top_up ELSE 0 END) AS top_from_go,
          SUM(CASE WHEN topup_source = 'mandiri' THEN saldo_top_up ELSE 0 END) AS top_from_mandiri,
          SUM(CASE WHEN topup_source = 'bca' THEN saldo_top_up ELSE 0 END) AS top_from_bca
        FROM daily_order
        GROUP BY daily_recap_id
      ) o ON o.daily_recap_id = dr.id
      LEFT JOIN (
        SELECT daily_recap_id, SUM(expense) AS total_fuel_expense
        FROM daily_order
        WHERE is_fuel_expense = 1
        GROUP BY daily_recap_id
      ) f ON f.daily_recap_id = dr.id
      LEFT JOIN (
        SELECT daily_recap_id, SUM(CAST(denom AS REAL) * qty) AS grand_total
        FROM petty_cash_item
        GROUP BY daily_recap_id
      ) pc ON pc.daily_recap_id = dr.id
      LEFT JOIN daily_extra de ON de.daily_recap_id = dr.id
    ''');
  }
}
