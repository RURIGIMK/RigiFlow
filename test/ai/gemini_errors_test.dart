import 'package:firebase_ai/firebase_ai.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rigiflow/features/ai_agent/gemini_service.dart';

void main() {
  test('App Check rejections point to the fix', () {
    final m = GeminiService.describe(ServerException('Firebase App Check token is invalid.'));
    expect(m, contains('App Check'));
  });

  test('disabled API says to switch on AI Logic', () {
    final m = GeminiService.describe(
        ServerException('Firebase AI Logic API has not been used in project 123 before or it is disabled.'));
    expect(m, contains('AI Logic'));
  });

  test('quota errors are readable', () {
    expect(GeminiService.describe(ServerException('Quota exceeded for requests')), contains('quota'));
  });

  test('retired model names trigger the fallback', () {
    expect(GeminiService.isModelUnavailable(ServerException('models/gemini-x is not found for API version v1beta')), isTrue);
    expect(GeminiService.isModelUnavailable(ServerException('Firebase App Check token is invalid.')), isFalse);
  });
}
