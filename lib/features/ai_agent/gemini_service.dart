import 'package:firebase_ai/firebase_ai.dart';

class GeminiException implements Exception {
  final String message;
  GeminiException(this.message);
  @override
  String toString() => message;
}

class GeminiService {
  static final GeminiService _instance = GeminiService._internal();
  factory GeminiService() => _instance;
  GeminiService._internal();

  GenerativeModel? _plainModel;

  /// Pass tools/systemInstruction for an agentic (function-calling) model;
  /// call with no arguments for the plain text-generation model used by
  /// report generation.
  GenerativeModel getModel({List<Tool>? tools, Content? systemInstruction}) {
    if (tools != null || systemInstruction != null) {
      return FirebaseAI.googleAI().generativeModel(
        model: 'gemini-3.1-flash-lite',
        tools: tools,
        systemInstruction: systemInstruction,
      );
    }
    _plainModel ??= FirebaseAI.googleAI().generativeModel(model: 'gemini-3.1-flash-lite');
    return _plainModel!;
  }

  Future<String> generateText(String prompt) async {
    try {
      final response = await getModel()
          .generateContent([Content.text(prompt)])
          .timeout(const Duration(seconds: 30));
      final text = response.text;
      if (text == null || text.trim().isEmpty) {
        throw GeminiException('Gemini returned an empty response.');
      }
      return text.trim();
    } on GeminiException {
      rethrow;
    } catch (e) {
      throw GeminiException('Gemini request failed: $e');
    }
  }
}