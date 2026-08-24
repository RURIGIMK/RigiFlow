import 'package:google_generative_ai/google_generative_ai.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';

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

  GenerativeModel? _model;

  GenerativeModel _getModel() {
    final apiKey = dotenv.env['GEMINI_API_KEY'];
    if (apiKey == null || apiKey.isEmpty) {
      throw GeminiException('Missing Gemini API key — check your .env file.');
    }
    // gemini-3.1-flash-lite: GA (not preview), free tier, explicitly
    // designed for simple/cost-efficient data-processing tasks like
    // turning a small aggregated summary into a written report.
    _model ??= GenerativeModel(model: 'gemini-3.1-flash-lite', apiKey: apiKey);
    return _model!;
  }

  Future<String> generateText(String prompt) async {
    try {
      final model = _getModel();
      final response = await model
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