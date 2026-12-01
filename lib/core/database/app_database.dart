import 'dart:async';

import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

/// Single owner of the on-device SQLite file and its schema.
///
/// Every feature (transactions, accounts, pay, budgets, goals, loans,
/// CDSC movements) lives in this one database so cross-feature queries
/// (net worth, bill status, budget progress) are plain SQL joins and a
/// single migration path covers everything.
///
/// The background SMS isolate opens this too, so it must stay free of
/// Flutter/Riverpod dependencies.
class AppDatabase {
  static final AppDatabase _instance = AppDatabase._internal();
  factory AppDatabase() => _instance;
  AppDatabase._internal();

  static const int schemaVersion = 3;

  /// Tests point this at an in-memory or temp path.
  static String? overridePath;

  Database? _db;
  Completer<Database>? _initCompleter;

  Future<Database> get database async {
    if (_db != null && _db!.isOpen) return _db!;
    if (_initCompleter != null) return _initCompleter!.future;

    _initCompleter = Completer<Database>();
    try {
      _db = await _open();
      _initCompleter!.complete(_db);
    } catch (e) {
      _initCompleter!.completeError(e);
      _initCompleter = null;
      rethrow;
    }
    return _db!;
  }

  Future<Database> _open() async {
    final path = overridePath ?? join(await getDatabasesPath(), 'rigiflow.db');
    return openDatabase(
      path,
      version: schemaVersion,
      onConfigure: (db) async {
        try {
          await db.rawQuery('PRAGMA journal_mode=WAL');
        } catch (_) {}
        try {
          await db.execute('PRAGMA synchronous=NORMAL');
        } catch (_) {}
      },
      onCreate: (db, version) async {
        await _createTransactionsV2(db);
        await _migrateToV3(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute(
              'CREATE INDEX IF NOT EXISTS idx_transactions_timestamp ON transactions (timestamp DESC)');
        }
        if (oldVersion < 3) {
          await _migrateToV3(db);
        }
      },
    );
  }

  static Future<void> _createTransactionsV2(Database db) async {
    await db.execute('''
      CREATE TABLE transactions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        raw_sms TEXT NOT NULL,
        amount REAL NOT NULL,
        direction TEXT NOT NULL,
        source TEXT NOT NULL,
        counterparty TEXT,
        transaction_code TEXT UNIQUE,
        category TEXT NOT NULL DEFAULT 'Uncategorized',
        timestamp INTEGER NOT NULL,
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_transactions_timestamp ON transactions (timestamp DESC)');
  }

  /// v3: accounts, pay loop, budgets, goals, loans, CDSC and a stable
  /// `sync_id` on transactions so SMS, statement imports and cloud
  /// mirrors all de-duplicate against each other.
  static Future<void> _migrateToV3(Database db) async {
    const newTxColumns = {
      'sync_id': 'TEXT',
      'fee': 'REAL',
      'balance_after': 'REAL',
      'reference': 'TEXT',
      'account_key': 'TEXT',
      'origin': "TEXT NOT NULL DEFAULT 'sms'",
    };
    final existing = (await db.rawQuery('PRAGMA table_info(transactions)'))
        .map((r) => r['name'] as String)
        .toSet();
    for (final entry in newTxColumns.entries) {
      if (!existing.contains(entry.key)) {
        await db.execute('ALTER TABLE transactions ADD COLUMN ${entry.key} ${entry.value}');
      }
    }

    // Backfill sync ids exactly as FirestoreSyncService named documents
    // before v3, so existing cloud docs keep their ids.
    await db.execute('''
      UPDATE transactions SET sync_id = COALESCE(transaction_code,
        source || '_' || timestamp || '_' || printf('%.2f', amount))
      WHERE sync_id IS NULL
    ''');
    await db.execute('''
      DELETE FROM transactions WHERE id NOT IN (
        SELECT MIN(id) FROM transactions GROUP BY sync_id
      )
    ''');
    await db.execute(
        'CREATE UNIQUE INDEX IF NOT EXISTS idx_transactions_sync_id ON transactions (sync_id)');
    await db.execute(
        'CREATE INDEX IF NOT EXISTS idx_transactions_category ON transactions (category, timestamp)');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS accounts (
        key TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        type TEXT NOT NULL,
        institution TEXT,
        balance REAL,
        balance_updated_at INTEGER,
        include_in_net_worth INTEGER NOT NULL DEFAULT 1,
        is_manual INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS payees (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        kind TEXT NOT NULL,
        number TEXT NOT NULL,
        account_ref TEXT,
        category TEXT,
        default_amount REAL,
        match_hint TEXT,
        favorite INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS bills (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        payee_id INTEGER NOT NULL,
        amount REAL NOT NULL,
        due_day INTEGER NOT NULL,
        active INTEGER NOT NULL DEFAULT 1,
        created_at INTEGER NOT NULL,
        FOREIGN KEY (payee_id) REFERENCES payees (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS payment_intents (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        payee_id INTEGER NOT NULL,
        bill_id INTEGER,
        amount REAL NOT NULL,
        created_at INTEGER NOT NULL,
        status TEXT NOT NULL DEFAULT 'pending',
        transaction_id INTEGER
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS budgets (
        category TEXT PRIMARY KEY,
        monthly_limit REAL NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS goals (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        target REAL NOT NULL,
        saved REAL NOT NULL DEFAULT 0,
        target_date INTEGER,
        account_key TEXT,
        icon TEXT,
        created_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS loans (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        lender_key TEXT UNIQUE,
        lender TEXT NOT NULL,
        kind TEXT NOT NULL,
        principal REAL,
        outstanding REAL NOT NULL DEFAULT 0,
        due_date INTEGER,
        fees_paid REAL NOT NULL DEFAULT 0,
        note TEXT,
        updated_at INTEGER NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS category_overrides (
        match_key TEXT PRIMARY KEY,
        category TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS cdsc_movements (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sync_id TEXT UNIQUE,
        security TEXT NOT NULL,
        quantity REAL NOT NULL,
        raw TEXT NOT NULL,
        timestamp INTEGER NOT NULL,
        applied INTEGER NOT NULL DEFAULT 0
      )
    ''');
  }

  /// Wipes every table — used by "Delete data on this device" and when a
  /// viewer device switches which household it mirrors.
  Future<void> clearAll() async {
    final db = await database;
    await db.transaction((txn) async {
      for (final t in [
        'transactions',
        'accounts',
        'payees',
        'bills',
        'payment_intents',
        'budgets',
        'goals',
        'loans',
        'category_overrides',
        'cdsc_movements',
      ]) {
        await txn.delete(t);
      }
    });
  }

  Future<void> close() async {
    if (_db != null && _db!.isOpen) {
      await _db!.close();
    }
    _db = null;
    _initCompleter = null;
  }
}
