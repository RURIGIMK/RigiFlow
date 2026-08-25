import 'package:firebase_ai/firebase_ai.dart';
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

  static const _systemInstructionText = '''
You are RigiFlow's finance assistant. Answer questions about the user's spending using only the tools provided — never invent numbers. Dates must be in YYYY-MM-DD format when calling tools. If a category name the user mentions doesn't exactly match a valid category, call listCategories first to find the right one. Always answer in KES. Keep answers short and conversational — 1-3 sentences unless more detail is clearly needed.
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
  Future<String> ask(String question) async {
    final model = GeminiService().getModel(
      tools: [
        Tool.functionDeclarations([
          _getCategorySpendFn,
          _getTotalSpendFn,
          _getTotalIncomeFn,
          _listCategoriesFn,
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
    if (answer.isEmpty) throw Exception('No response generated.');
    return answer;
  }
}