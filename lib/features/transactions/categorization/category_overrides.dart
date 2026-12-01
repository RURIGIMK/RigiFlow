import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import 'category_rules.dart';

/// Categories the user taught RigiFlow ("always put JOHN DOE under
/// Family & Friends"). Checked before the built-in keyword rules.
class CategoryOverrides {
  Future<Database> get _db => AppDatabase().database;

  Future<String?> lookup(String? counterparty) async {
    final key = CategoryRules.matchKey(counterparty);
    if (key == null) return null;
    final db = await _db;
    final rows = await db.query('category_overrides', where: 'match_key = ?', whereArgs: [key], limit: 1);
    return rows.isEmpty ? null : rows.first['category'] as String;
  }

  Future<void> remember(String counterparty, String category) async {
    final key = CategoryRules.matchKey(counterparty);
    if (key == null) return;
    final db = await _db;
    await db.insert('category_overrides', {'match_key': key, 'category': category},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Applies a remembered category to all past transactions from the
  /// same counterparty. Returns how many changed.
  Future<int> applyToHistory(String counterparty, String category) async {
    final key = CategoryRules.matchKey(counterparty);
    if (key == null) return 0;
    final db = await _db;
    final rows = await db.query('transactions', columns: ['id', 'counterparty'], where: 'counterparty IS NOT NULL');
    final ids = rows
        .where((r) => CategoryRules.matchKey(r['counterparty'] as String?) == key)
        .map((r) => r['id'] as int)
        .toList();
    if (ids.isEmpty) return 0;
    final placeholders = List.filled(ids.length, '?').join(',');
    return db.update('transactions', {'category': category}, where: 'id IN ($placeholders)', whereArgs: ids);
  }
}
