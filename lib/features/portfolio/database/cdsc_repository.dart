import 'package:sqflite/sqflite.dart';

import '../../../core/database/app_database.dart';
import '../../ingestion/parsing/parse_result.dart';

class StoredCdscMovement {
  final int id;
  final String security;
  final double quantity;
  final String raw;
  final DateTime at;
  final bool applied;
  const StoredCdscMovement({
    required this.id,
    required this.security,
    required this.quantity,
    required this.raw,
    required this.at,
    required this.applied,
  });
}

/// Share movements read from CDSC alerts, waiting to be applied to your
/// holdings (applying is a one-tap confirm, never silent).
class CdscRepository {
  Future<Database> get _db => AppDatabase().database;

  Future<void> insert(CdscMovement m) async {
    final db = await _db;
    await db.insert(
      'cdsc_movements',
      {
        'sync_id': m.syncId,
        'security': m.security,
        'quantity': m.quantity,
        'raw': m.raw,
        'timestamp': m.at.millisecondsSinceEpoch,
        'applied': 0,
      },
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<List<StoredCdscMovement>> getAll({bool pendingOnly = false}) async {
    final db = await _db;
    final rows = await db.query(
      'cdsc_movements',
      where: pendingOnly ? 'applied = 0' : null,
      orderBy: 'timestamp DESC',
    );
    return rows
        .map((r) => StoredCdscMovement(
              id: r['id'] as int,
              security: r['security'] as String,
              quantity: (r['quantity'] as num).toDouble(),
              raw: r['raw'] as String,
              at: DateTime.fromMillisecondsSinceEpoch((r['timestamp'] as num).toInt()),
              applied: (r['applied'] as num) == 1,
            ))
        .toList();
  }

  Future<void> markApplied(int id) async {
    final db = await _db;
    await db.update('cdsc_movements', {'applied': 1}, where: 'id = ?', whereArgs: [id]);
  }

  Future<void> dismiss(int id) async {
    final db = await _db;
    await db.delete('cdsc_movements', where: 'id = ?', whereArgs: [id]);
  }
}
