import 'package:firebase_ai/firebase_ai.dart';
import '../accounts/accounts_repository.dart';
import '../budgets/budgets_repository.dart';
import '../goals/goals_repository.dart';
import '../loans/loans_repository.dart';
import '../pay/pay_repository.dart';
import '../transactions/database/transaction_db.dart';
import '../ingestion/models/transaction_model.dart';
import '../transactions/models/category.dart';
import 'gemini_service.dart';

class FinanceAgent {
  final TransactionDatabase _db = TransactionDatabase();

  static final FunctionDeclaration _getCategorySpendFn = FunctionDeclaration(
    'getCategorySpend',
    'Gets the total amount spent in one category over a date range.',
    parameters: {
      'category': Schema(SchemaType.string, description: 'Exact category name, e.g. "Food & Groceries"'),
      'startDate': Schema(SchemaType.string, description: 'Start date, format YYYY-MM-DD'),
      'endDate': Schema(SchemaType.string, description: 'End date, format YYYY-MM-DD'),
    },
  );

  static final FunctionDeclaration _getTotalSpendFn = FunctionDeclaration(
    'getTotalSpend',
    'Gets total money spent (all categories except Savings) over a date range.',
    parameters: {
      'startDate': Schema(SchemaType.string, description: 'Start date, format YYYY-MM-DD'),
      'endDate': Schema(SchemaType.string, description: 'End date, format YYYY-MM-DD'),
    },
  );

  static final FunctionDeclaration _getTotalIncomeFn = FunctionDeclaration(
    'getTotalIncome',
    'Gets total money received over a date range.',
    parameters: {
      'startDate': Schema(SchemaType.string, description: 'Start date, format YYYY-MM-DD'),
      'endDate': Schema(SchemaType.string, description: 'End date, format YYYY-MM-DD'),
    },
  );

  static final FunctionDeclaration _listCategoriesFn = FunctionDeclaration(
    'listCategories',
    "Lists the exact valid category names, to map the user's wording to the right one.",
    parameters: {},
  );

  static final FunctionDeclaration _getBudgetsFn = FunctionDeclaration(
    'getBudgets',
    "Gets this month's budgets: limit, amount spent so far, and amount left per category.",
    parameters: {},
  );

  static final FunctionDeclaration _getBalancesFn = FunctionDeclaration(
    'getBalances',
    'Gets the latest known balance of each account (M-PESA, banks, cash, SACCO) and total debts.',
    parameters: {},
  );

  static final FunctionDeclaration _getBillsFn = FunctionDeclaration(
    'getBills',
    "Gets the user's monthly bills with due date, amount and whether this month's one is paid.",
    parameters: {},
  );

  static final FunctionDeclaration _getGoalsFn = FunctionDeclaration(
    'getGoals',
    'Gets savings goals with target, amount saved and the monthly amount needed to hit the deadline.',
    parameters: {},
  );

  static const _systemInstructionText = '''
You are RigiFlow's finance assistant. Answer questions about the user's spending, budgets, balances, bills and goals using only the tools provided — never invent numbers. Dates must be in YYYY-MM-DD format when calling tools. If a category name the user mentions doesn't exactly match a valid category, call listCategories first to find the right one. Always answer in KES. Keep answers short and conversational — 1-3 sentences unless more detail is clearly needed.
''';

  Future<Map<String, dynamic>> _handleFunctionCall(FunctionCall call) async {
    switch (call.name) {
      case 'getCategorySpend':
        final category = call.args['category'] as String;
        final start = DateTime.parse(call.args['startDate'] as String);
        final end = DateTime.parse(call.args['endDate'] as String);
        final totals = await _db.getCategoryTotals(start: start, end: end);
        return {'category': category, 'total': totals[category] ?? 0.0, 'currency': 'KES'};

      case 'getTotalSpend':
        final start = DateTime.parse(call.args['startDate'] as String);
        final end = DateTime.parse(call.args['endDate'] as String);
        final totals = await _db.getCategoryTotals(start: start, end: end);
        return {'total': totals.values.fold(0.0, (s, v) => s + v), 'currency': 'KES'};

      case 'getTotalIncome':
        final start = DateTime.parse(call.args['startDate'] as String);
        final end = DateTime.parse(call.args['endDate'] as String);
        final totals = await _db.getCategoryTotals(
            start: start, end: end, direction: TransactionDirection.moneyIn);
        return {'total': totals.values.fold(0.0, (s, v) => s + v), 'currency': 'KES'};

      case 'getBudgets':
        final list = await BudgetsRepository().progress();
        return {
          'budgets': [
            for (final b in list)
              {'category': b.budget.category, 'limit': b.budget.monthlyLimit, 'spent': b.spent, 'left': b.remaining}
          ],
          'currency': 'KES',
        };

      case 'getBalances':
        final accounts = await AccountsRepository().getAll();
        final debt = await LoansRepository().totalOutstanding();
        return {
          'accounts': [
            for (final a in accounts)
              {'name': a.name, 'balance': a.balance, 'asOf': a.balanceUpdatedAt?.toIso8601String().split('T')[0]}
          ],
          'totalDebt': debt,
          'currency': 'KES',
        };

      case 'getBills':
        final bills = await PayRepository().billStatuses();
        return {
          'bills': [
            for (final b in bills)
              {
                'name': b.payee.name,
                'amount': b.bill.amount,
                'due': b.dueDate.toIso8601String().split('T')[0],
                'status': b.state.name,
              }
          ],
          'currency': 'KES',
        };

      case 'getGoals':
        final goals = await GoalsRepository().progress();
        return {
          'goals': [
            for (final g in goals)
              {
                'name': g.goal.name,
                'target': g.goal.target,
                'saved': g.current,
                'monthlyNeeded': g.monthlyNeeded,
              }
          ],
          'currency': 'KES',
        };

      case 'listCategories':
        return {'categories': Categories.names};

      default:
        return {'error': 'Unknown function: ${call.name}'};
    }
  }

  /// The agentic loop: send the question, execute any function calls the
  /// model requests against the real local database, feed results back,
  /// repeat until it returns a final text answer. Capped at 6 rounds so a
  /// misbehaving model can't loop forever.
  Future<String> ask(String question) => GeminiService().run((getModel) async {
        final model = getModel(
          tools: [
            Tool.functionDeclarations([
              _getCategorySpendFn,
              _getTotalSpendFn,
              _getTotalIncomeFn,
              _listCategoriesFn,
              _getBudgetsFn,
              _getBalancesFn,
              _getBillsFn,
              _getGoalsFn,
            ]),
          ],
          systemInstruction: Content.text(
            '$_systemInstructionText\nToday\'s date is ${DateTime.now().toIso8601String().split('T')[0]}.',
          ),
        );

        final chat = model.startChat();
        var response = await chat.sendMessage(Content.text(question));

        int rounds = 0;
        while (response.functionCalls.isNotEmpty && rounds < 6) {
          rounds++;
          final functionResponses = <FunctionResponse>[];
          for (final call in response.functionCalls) {
            try {
              functionResponses.add(FunctionResponse(call.name, await _handleFunctionCall(call)));
            } catch (e) {
              functionResponses.add(FunctionResponse(call.name, {'error': e.toString()}));
            }
          }
          response = await chat.sendMessage(Content.functionResponses(functionResponses));
        }

        final answer = response.text?.trim() ?? '';
        if (answer.isEmpty) throw GeminiException('Gemini sent back an empty answer. Try again.');
        return answer;
      });
}
