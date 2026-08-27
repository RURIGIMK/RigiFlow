import 'package:firebase_ai/firebase_ai.dart';
import 'package:firebase_app_check/firebase_app_check.dart';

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

  /// The critical piece: App Check must be passed explicitly here.
  /// Unlike Firebase Auth (which wires up an activated App Check
  /// instance automatically), firebase_ai does not — without this,
  /// every request goes out with no App Check token attached at all,
  /// regardless of how correctly a token is registered in Console.
  GenerativeModel getModel({List<Tool>? tools, Content? systemInstruction}) {
    final ai = FirebaseAI.googleAI(appCheck: FirebaseAppCheck.instance);

    if (tools != null || systemInstruction != null) {
      return ai.generativeModel(
        model: 'gemini-3.6-flash',
        tools: tools,
        systemInstruction: systemInstruction,
      );
    }
    _plainModel ??= ai.generativeModel(model: 'gemini-3.6-flash');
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