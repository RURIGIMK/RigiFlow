import 'package:flutter_test/flutter_test.dart';
import 'package:rigiflow/core/database/app_database.dart';
import 'package:rigiflow/features/transactions/database/transaction_db.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('a v2 database upgrades to v3 keeping rows and their cloud ids', () async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = await databaseFactory.getDatabasesPath();
    final path = '$dir/migration_test_${DateTime.now().microsecondsSinceEpoch}.db';

    // The exact v2 schema shipped before this change.
    final v2 = await openDatabase(path, version: 2, onCreate: (db, _) async {
      await db.execute('''
        CREATE TABLE transactions (
          id INTEGER PRIMARY KEY AUTOINCREMENT, raw_sms TEXT NOT NULL, amount REAL NOT NULL,
          direction TEXT NOT NULL, source TEXT NOT NULL, counterparty TEXT, transaction_code TEXT UNIQUE,
          category TEXT NOT NULL DEFAULT 'Uncategorized', timestamp INTEGER NOT NULL, created_at INTEGER NOT NULL)''');
      await db.execute('CREATE INDEX idx_transactions_timestamp ON transactions (timestamp DESC)');
    });
    await v2.insert('transactions', {
      'raw_sms': 'x', 'amount': 100.0, 'direction': 'moneyOut', 'source': 'mpesa',
      'transaction_code': 'ABC1234567', 'category': 'Transport', 'timestamp': 1000, 'created_at': 1000,
    });
    await v2.insert('transactions', {
      'raw_sms': 'y', 'amount': 50.0, 'direction': 'moneyIn', 'source': 'equity',
      'category': 'Uncategorized', 'timestamp': 2000, 'created_at': 2000,
    });
    await v2.close();

    await AppDatabase().close();
    AppDatabase.overridePath = path;
    final all = await TransactionDatabase().getAll();
    expect(all, hasLength(2));
    expect(all.map((t) => t.syncId), containsAll(['ABC1234567', 'equity_2000_50.00']));

    final db = await AppDatabase().database;
    final tables = (await db.rawQuery("SELECT name FROM sqlite_master WHERE type='table'")).map((r) => r['name']).toSet();
    expect(tables, containsAll(['accounts', 'payees', 'bills', 'budgets', 'goals', 'loans', 'cdsc_movements']));
    await AppDatabase().close();
  });
}
