import 'package:sqflite/sqflite.dart';

import '../../core/database/app_database.dart';
import '../ingestion/parsing/parse_result.dart';

/// A debt: Fuliza (tracked automatically from SMS) or any loan you add.
class Loan {
  final int? id;
  final String? lenderKey;
  final String lender;
  final String kind; // 'fuliza' | 'manual'
  final double? principal;
  final double outstanding;
  final DateTime? dueDate;
  final double feesPaid;
  final String? note;
  final DateTime updatedAt;

  const Loan({
    this.id,
    this.lenderKey,
    required this.lender,
    required this.kind,
    this.principal,
    required this.outstanding,
    this.dueDate,
    this.feesPaid = 0,
    this.note,
    required this.updatedAt,
  });

  bool get isFuliza => kind == 'fuliza';

  Map<String, dynamic> toMap() => {
        'id': id,
        'lender_key': lenderKey,
        'lender': lender,
        'kind': kind,
        'principal': principal,
        'outstanding': outstanding,
        'due_date': dueDate?.millisecondsSinceEpoch,
        'fees_paid': feesPaid,
        'note': note,
        'updated_at': updatedAt.millisecondsSinceEpoch,
      };

  factory Loan.fromMap(Map<String, dynamic> m) => Loan(
        id: m['id'] as int?,
        lenderKey: m['lender_key'] as String?,
        lender: m['lender'] as String,
        kind: m['kind'] as String,
        principal: (m['principal'] as num?)?.toDouble(),
        outstanding: (m['outstanding'] as num).toDouble(),
        dueDate: m['due_date'] == null ? null : DateTime.fromMillisecondsSinceEpoch((m['due_date'] as num).toInt()),
        feesPaid: (m['fees_paid'] as num? ?? 0).toDouble(),
        note: m['note'] as String?,
        updatedAt: DateTime.fromMillisecondsSinceEpoch((m['updated_at'] as num).toInt()),
      );
}

class LoansRepository {
  static const fulizaKey = 'fuliza';

  Future<Database> get _db => AppDatabase().database;

  Future<List<Loan>> getAll() async {
    final db = await _db;
    final rows = await db.query('loans', orderBy: 'outstanding DESC');
    return rows.map(Loan.fromMap).toList();
  }

  Future<double> totalOutstanding() async {
    final all = await getAll();
    return all.fold<double>(0.0, (s, l) => s + l.outstanding);
  }

  /// Folds a Fuliza SMS into the running Fuliza record. Draw messages
  /// state the new total outstanding; repayments state what's left (or
  /// "fully"), so the latest message is the source of truth. Access fees
  /// accumulate so you can see what overdrafts have cost you.
  Future<void> applyFuliza(FulizaEvent e) async {
    final db = await _db;
    final rows = await db.query('loans', where: 'lender_key = ?', whereArgs: [fulizaKey], limit: 1);
    final existing = rows.isEmpty ? null : Loan.fromMap(rows.first);

    if (existing != null && existing.updatedAt.isAfter(e.at)) {
      // An older message from an inbox import: only count its fee.
      if (e.accessFee != null) {
        await db.update('loans', {'fees_paid': existing.feesPaid + e.accessFee!},
            where: 'lender_key = ?', whereArgs: [fulizaKey]);
      }
      return;
    }

    double outstanding = existing?.outstanding ?? 0;
    if (e.outstanding != null) {
      outstanding = e.outstanding!;
    } else if (e.kind == FulizaEventKind.drawn) {
      outstanding += e.amount + (e.accessFee ?? 0);
    } else {
      outstanding = (outstanding - e.amount).clamp(0, double.infinity).toDouble();
    }

    final updated = Loan(
      id: existing?.id,
      lenderKey: fulizaKey,
      lender: 'Fuliza M-PESA',
      kind: 'fuliza',
      outstanding: outstanding,
      dueDate: outstanding == 0 ? null : (e.dueDate ?? existing?.dueDate),
      feesPaid: (existing?.feesPaid ?? 0) + (e.accessFee ?? 0),
      updatedAt: e.at,
    );
    await db.insert('loans', updated.toMap()..remove('id'), conflictAlgorithm: ConflictAlgorithm.ignore);
    await db.update('loans', updated.toMap()..remove('id'), where: 'lender_key = ?', whereArgs: [fulizaKey]);
  }

  Future<void> save(Loan loan) async {
    final db = await _db;
    if (loan.id == null) {
      await db.insert('loans', loan.toMap()..remove('id'));
    } else {
      await db.update('loans', loan.toMap(), where: 'id = ?', whereArgs: [loan.id]);
    }
  }

  Future<void> delete(int id) async {
    final db = await _db;
    await db.delete('loans', where: 'id = ?', whereArgs: [id]);
  }
}
