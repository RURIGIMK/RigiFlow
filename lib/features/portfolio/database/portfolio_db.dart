import 'package:sqflite/sqflite.dart';
import 'package:path/path.dart';
import '../models/holding.dart';

class PortfolioDatabase {
  static final PortfolioDatabase _instance = PortfolioDatabase._internal();
  factory PortfolioDatabase() => _instance;
  PortfolioDatabase._internal();

  Database? _db;

  Future<Database> get database async {
    if (_db != null && _db!.isOpen) return _db!;
    _db = await _initDb();
    return _db!;
  }

  Future<Database> _initDb() async {
    final path = join(await getDatabasesPath(), 'rigiflow_portfolio.db');
    return openDatabase(
      path,
      version: 1,
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE holdings (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            ticker_symbol TEXT NOT NULL,
            company_name TEXT NOT NULL,
            shares_owned REAL NOT NULL,
            purchase_price_per_share REAL,
            added_at INTEGER NOT NULL
          )
        ''');
      },
    );
  }

  Future<Holding> addHolding(Holding holding) async {
    final db = await database;
    final id = await db.insert('holdings', holding.toMap()..remove('id'));
    return holding.copyWith(id: id);
  }

  Future<List<Holding>> getAllHoldings() async {
    final db = await database;
    final maps = await db.query('holdings', orderBy: 'added_at DESC');
    return maps.map((m) => Holding.fromMap(m)).toList();
  }

  Future<void> deleteHolding(int id) async {
    final db = await database;
    await db.delete('holdings', where: 'id = ?', whereArgs: [id]);
  }

  Future<void> updateShares(int id, double newShares) async {
    final db = await database;
    await db.update('holdings', {'shares_owned': newShares}, where: 'id = ?', whereArgs: [id]);
  }
}