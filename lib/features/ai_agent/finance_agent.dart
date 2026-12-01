import '../accounts/accounts_repository.dart';
import '../budgets/budgets_repository.dart';
import '../ingestion/models/transaction_model.dart';
import '../loans/loans_repository.dart';
import '../transactions/database/transaction_db.dart';
import '../transactions/models/category.dart';
import 'ai_client.dart';

/// Answers questions about your money. The model never sees raw SMS: it
/// calls these tools, which query the local database and return totals.
class FinanceAgent {
  final AiClient _ai;
  final TransactionDatabase _db = TransactionDatabase();
  FinanceAgent({AiClient? client}) : _ai = client ?? AiClient();

  static const _dates = {
    'startDate': {'type': 'string', 'description': 'Start date, YYYY-MM-DD'},
    'endDate': {'type': 'string', 'description': 'End date, YYYY-MM-DD'},
  };

  DateTime _d(Map<String, dynamic> a, String k) => DateTime.parse(a[k] as String);
  DateTime _end(Map<String, dynamic> a) => _d(a, 'endDate').add(const Duration(hours: 23, minutes: 59, seconds: 59));

  late final List<AiTool> tools = [
    AiTool(
      name: 'getCategorySpend',
      description: 'Total spent in one category between two dates.',
      parameters: {
        'type': 'object',
        'properties': {
          'category': {'type': 'string', 'description': 'Exact category name, e.g. "Food & Groceries"'},
          ..._dates,
        },
        'required': ['category', 'startDate', 'endDate'],
      },
      run: (a) async {
        final totals = await _db.getCategoryTotals(start: _d(a, 'startDate'), end: _end(a));
        return {'category': a['category'], 'total': totals[a['category']] ?? 0.0, 'currency': 'KES'};
      },
    ),
    AiTool(
      name: 'getSpendByCategory',
      description: 'Spending per category between two dates (excludes savings and transfers between own accounts).',
      parameters: {'type': 'object', 'properties': _dates, 'required': ['startDate', 'endDate']},
      run: (a) async {
        final totals = await _db.getCategoryTotals(start: _d(a, 'startDate'), end: _end(a));
        return {'byCategory': totals, 'total': totals.values.fold(0.0, (s, v) => s + v), 'currency': 'KES'};
      },
    ),
    AiTool(
      name: 'getTotalIncome',
      description: 'Total money received between two dates.',
      parameters: {'type': 'object', 'properties': _dates, 'required': ['startDate', 'endDate']},
      run: (a) async {
        final totals = await _db.getCategoryTotals(
            start: _d(a, 'startDate'), end: _end(a), direction: TransactionDirection.moneyIn);
        return {'total': totals.values.fold(0.0, (s, v) => s + v), 'currency': 'KES'};
      },
    ),
    AiTool(
      name: 'getMonthlyTotals',
      description: 'Money in and money out for every month on record.',
      parameters: {'type': 'object', 'properties': {}},
      run: (_) async {
        final months = await _db.getMonthlySummaries();
        return {
          'months': [for (final m in months) {'month': m.monthKey, 'in': m.totalIn, 'out': m.totalOut}],
          'currency': 'KES',
        };
      },
    ),
    AiTool(
      name: 'getBudgets',
      description: "This month's budgets: limit, spent so far and amount left per category.",
      parameters: {'type': 'object', 'properties': {}},
      run: (_) async {
        final list = await BudgetsRepository().progress();
        return {
          'budgets': [
            for (final b in list)
              {'category': b.budget.category, 'limit': b.budget.monthlyLimit, 'spent': b.spent, 'left': b.remaining}
          ],
          'currency': 'KES',
        };
      },
    ),
    AiTool(
      name: 'getBalances',
      description: 'Latest balance of each account from SMS (M-PESA, banks) and Fuliza owed.',
      parameters: {'type': 'object', 'properties': {}},
      run: (_) async {
        final accounts = await AccountsRepository().getAll();
        return {
          'accounts': [
            for (final a in accounts.where((a) => a.balance != null))
              {'name': a.name, 'balance': a.balance, 'asOf': a.balanceUpdatedAt?.toIso8601String().split('T')[0]}
          ],
          'fulizaAndLoansOwed': await LoansRepository().totalOutstanding(),
          'currency': 'KES',
        };
      },
    ),
    AiTool(
      name: 'listCategories',
      description: 'The exact category names, to map the user\'s wording to the right one.',
      parameters: {'type': 'object', 'properties': {}},
      run: (_) async => {'categories': Categories.names},
    ),
  ];

  static const _system = '''
You are RigiFlow's finance assistant for someone in Kenya. Answer using only numbers returned by the tools; never invent figures. Use dates in YYYY-MM-DD when calling tools. If a category the user mentions doesn't match exactly, call listCategories first. Amounts are in KES. Keep answers short and conversational (1-3 sentences) unless more detail is clearly needed. Plain text, no Markdown.''';

  Future<String> ask(String question) => _ai.complete(
        question,
        system: '$_system\nToday is ${DateTime.now().toIso8601String().split('T')[0]}.',
        tools: tools,
      );
}
