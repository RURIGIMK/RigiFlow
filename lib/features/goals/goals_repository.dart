import 'package:sqflite/sqflite.dart';

import '../../core/database/app_database.dart';
import '../accounts/accounts_repository.dart';

class Goal {
  final int? id;
  final String name;
  final double target;
  final double saved;
  final DateTime? targetDate;

  /// When set, progress follows that account's balance instead of
  /// manual top-ups (e.g. an MMF or M-Shwari pot for this goal).
  final String? accountKey;
  final String? icon;
  final DateTime createdAt;

  const Goal({
    this.id,
    required this.name,
    required this.target,
    this.saved = 0,
    this.targetDate,
    this.accountKey,
    this.icon,
    required this.createdAt,
  });

  Goal copyWith({String? name, double? target, double? saved, DateTime? targetDate, String? accountKey, String? icon}) => Goal(
        id: id,
        name: name ?? this.name,
        target: target ?? this.target,
        saved: saved ?? this.saved,
        targetDate: targetDate ?? this.targetDate,
        accountKey: accountKey ?? this.accountKey,
        icon: icon ?? this.icon,
        createdAt: createdAt,
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'target': target,
        'saved': saved,
        'target_date': targetDate?.millisecondsSinceEpoch,
        'account_key': accountKey,
        'icon': icon,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  factory Goal.fromMap(Map<String, dynamic> m) => Goal(
        id: m['id'] as int?,
        name: m['name'] as String,
        target: (m['target'] as num).toDouble(),
        saved: (m['saved'] as num? ?? 0).toDouble(),
        targetDate: m['target_date'] == null ? null : DateTime.fromMillisecondsSinceEpoch((m['target_date'] as num).toInt()),
        accountKey: m['account_key'] as String?,
        icon: m['icon'] as String?,
        createdAt: DateTime.fromMillisecondsSinceEpoch((m['created_at'] as num).toInt()),
      );
}

class GoalProgress {
  final Goal goal;
  final double current;
  final DateTime now;
  const GoalProgress({required this.goal, required this.current, required this.now});

  double get fraction => goal.target <= 0 ? 0 : (current / goal.target).clamp(0, 1).toDouble();
  double get remaining => (goal.target - current).clamp(0, double.infinity).toDouble();
  bool get done => current >= goal.target;

  /// Monthly amount needed to hit the target date, or null without one.
  double? get monthlyNeeded {
    final date = goal.targetDate;
    if (date == null || done) return null;
    final months = (date.year - now.year) * 12 + date.month - now.month;
    return remaining / (months < 1 ? 1 : months);
  }
}

class GoalsRepository {
  Future<Database> get _db => AppDatabase().database;

  Future<List<Goal>> getAll() async {
    final db = await _db;
    final rows = await db.query('goals', orderBy: 'created_at ASC');
    return rows.map(Goal.fromMap).toList();
  }

  Future<List<GoalProgress>> progress({DateTime? now}) async {
    final at = now ?? DateTime.now();
    final accounts = {for (final a in await AccountsRepository().getAll()) a.key: a};
    return (await getAll()).map((g) {
      final linked = g.accountKey == null ? null : accounts[g.accountKey];
      return GoalProgress(goal: g, current: linked?.balance ?? g.saved, now: at);
    }).toList();
  }

  Future<void> save(Goal g) async {
    final db = await _db;
    if (g.id == null) {
      await db.insert('goals', g.toMap()..remove('id'));
    } else {
      await db.update('goals', g.toMap(), where: 'id = ?', whereArgs: [g.id]);
    }
  }

  Future<void> addToSaved(Goal g, double amount) => save(g.copyWith(saved: g.saved + amount));

  Future<void> delete(int id) async {
    final db = await _db;
    await db.delete('goals', where: 'id = ?', whereArgs: [id]);
  }
}
