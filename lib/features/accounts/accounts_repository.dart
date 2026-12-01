import 'package:sqflite/sqflite.dart';

import '../../core/database/app_database.dart';
import '../ingestion/models/transaction_model.dart';
import '../ingestion/parsing/parse_result.dart';

enum AccountType { mobileMoney, bank, sacco, moneyMarket, cds, treasury, cash, other }

extension AccountTypeLabel on AccountType {
  String get label {
    switch (this) {
      case AccountType.mobileMoney:
        return 'Mobile money';
      case AccountType.bank:
        return 'Bank';
      case AccountType.sacco:
        return 'SACCO';
      case AccountType.moneyMarket:
        return 'Money market fund';
      case AccountType.cds:
        return 'CDS / shares';
      case AccountType.treasury:
        return 'T-bills & bonds';
      case AccountType.cash:
        return 'Cash';
      case AccountType.other:
        return 'Other';
    }
  }
}

/// A place money sits. SMS-backed accounts (M-PESA, each bank) are
/// created automatically the first time a balance is seen; the rest are
/// added by hand.
class Account {
  final String key;
  final String name;
  final AccountType type;
  final String? institution;
  final double? balance;
  final DateTime? balanceUpdatedAt;
  final bool includeInNetWorth;
  final bool isManual;
  final DateTime createdAt;

  const Account({
    required this.key,
    required this.name,
    required this.type,
    this.institution,
    this.balance,
    this.balanceUpdatedAt,
    this.includeInNetWorth = true,
    this.isManual = false,
    required this.createdAt,
  });

  Account copyWith({
    String? name,
    AccountType? type,
    double? balance,
    DateTime? balanceUpdatedAt,
    bool? includeInNetWorth,
  }) =>
      Account(
        key: key,
        name: name ?? this.name,
        type: type ?? this.type,
        institution: institution,
        balance: balance ?? this.balance,
        balanceUpdatedAt: balanceUpdatedAt ?? this.balanceUpdatedAt,
        includeInNetWorth: includeInNetWorth ?? this.includeInNetWorth,
        isManual: isManual,
        createdAt: createdAt,
      );

  Map<String, dynamic> toMap() => {
        'key': key,
        'name': name,
        'type': type.name,
        'institution': institution,
        'balance': balance,
        'balance_updated_at': balanceUpdatedAt?.millisecondsSinceEpoch,
        'include_in_net_worth': includeInNetWorth ? 1 : 0,
        'is_manual': isManual ? 1 : 0,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  factory Account.fromMap(Map<String, dynamic> m) => Account(
        key: m['key'] as String,
        name: m['name'] as String,
        type: AccountType.values.firstWhere((t) => t.name == m['type'], orElse: () => AccountType.other),
        institution: m['institution'] as String?,
        balance: (m['balance'] as num?)?.toDouble(),
        balanceUpdatedAt: m['balance_updated_at'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch((m['balance_updated_at'] as num).toInt()),
        includeInNetWorth: (m['include_in_net_worth'] as num? ?? 1) == 1,
        isManual: (m['is_manual'] as num? ?? 0) == 1,
        createdAt: DateTime.fromMillisecondsSinceEpoch((m['created_at'] as num? ?? 0).toInt()),
      );
}

class AccountsRepository {
  Future<Database> get _db => AppDatabase().database;

  Future<List<Account>> getAll() async {
    final db = await _db;
    final rows = await db.query('accounts', orderBy: 'is_manual ASC, created_at ASC');
    return rows.map(Account.fromMap).toList();
  }

  Future<Account?> get(String key) async {
    final db = await _db;
    final rows = await db.query('accounts', where: 'key = ?', whereArgs: [key], limit: 1);
    return rows.isEmpty ? null : Account.fromMap(rows.first);
  }

  /// Applies a balance from an SMS, creating the account the first time.
  /// Older messages (e.g. during an inbox import) never overwrite a newer
  /// balance.
  Future<void> applyBalance(BalanceUpdate update) async {
    final db = await _db;
    final existing = await get(update.accountKey);
    if (existing == null) {
      await db.insert(
        'accounts',
        Account(
          key: update.accountKey,
          name: update.source.label,
          type: update.source == TransactionSource.mpesa ? AccountType.mobileMoney : AccountType.bank,
          institution: update.source.label,
          balance: update.balance,
          balanceUpdatedAt: update.at,
          createdAt: DateTime.now(),
        ).toMap(),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
      return;
    }
    if (existing.balanceUpdatedAt != null && existing.balanceUpdatedAt!.isAfter(update.at)) return;
    await db.update(
      'accounts',
      {'balance': update.balance, 'balance_updated_at': update.at.millisecondsSinceEpoch},
      where: 'key = ?',
      whereArgs: [update.accountKey],
    );
  }

  /// Makes sure an SMS-backed account exists even before a balance is
  /// seen, so transfer detection knows you hold it.
  Future<void> ensureForSource(TransactionSource source) async {
    if (source == TransactionSource.unknown || source == TransactionSource.manual) return;
    final db = await _db;
    await db.insert(
      'accounts',
      Account(
        key: source.accountKey,
        name: source.label,
        type: source == TransactionSource.mpesa ? AccountType.mobileMoney : AccountType.bank,
        institution: source.label,
        createdAt: DateTime.now(),
      ).toMap(),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  Future<void> upsert(Account account) async {
    final db = await _db;
    await db.insert('accounts', account.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> delete(String key) async {
    final db = await _db;
    await db.delete('accounts', where: 'key = ?', whereArgs: [key]);
  }

  Future<Set<String>> heldInstitutionKeys() async {
    final all = await getAll();
    return all.map((a) => a.key).toSet();
  }
}
