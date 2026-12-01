import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:rigiflow/features/ai_agent/ai_client.dart';

void main() {
  group('AiConfig.fromEnv', () {
    test('no key means not configured', () {
      expect(AiConfig.fromEnv({}), isNull);
      expect(AiConfig.fromEnv({'OPENAI_API_KEY': '  '}), isNull);
    });

    test('OpenAI key picks ChatGPT', () {
      final c = AiConfig.fromEnv({'OPENAI_API_KEY': 'sk-x'})!;
      expect(c.provider, 'openai');
      expect(c.endpoint.host, 'api.openai.com');
    });

    test('Gemini key uses the plain API, no Firebase', () {
      final c = AiConfig.fromEnv({'GEMINI_API_KEY': 'g-x'})!;
      expect(c.provider, 'gemini');
      expect(c.endpoint.host, 'generativelanguage.googleapis.com');
    });

    test('AI_MODEL overrides the model', () {
      expect(AiConfig.fromEnv({'GEMINI_API_KEY': 'g', 'AI_MODEL': 'custom'})!.model, 'custom');
    });
  });

  AiClient client(http.Client mock) =>
      AiClient(config: AiConfig.fromEnv({'OPENAI_API_KEY': 'sk-test'}), httpClient: mock);

  test('runs a tool call, then returns the answer', () async {
    final sent = <Map<String, dynamic>>[];
    final mock = MockClient((req) async {
      expect(req.headers['Authorization'], 'Bearer sk-test');
      final body = jsonDecode(req.body) as Map<String, dynamic>;
      sent.add(body);
      if (sent.length == 1) {
        return http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {
                    'role': 'assistant',
                    'content': null,
                    'tool_calls': [
                      {
                        'id': 'call_1',
                        'type': 'function',
                        'function': {'name': 'getTotal', 'arguments': '{"month":"2026-11"}'}
                      }
                    ]
                  }
                }
              ]
            }),
            200);
      }
      final toolMsg = (body['messages'] as List).last as Map<String, dynamic>;
      expect(toolMsg['role'], 'tool');
      expect(jsonDecode(toolMsg['content'] as String)['total'], 4200);
      return http.Response(
          jsonEncode({
            'choices': [
              {'message': {'role': 'assistant', 'content': 'You spent KES 4,200.'}}
            ]
          }),
          200);
    });

    final answer = await client(mock).complete('How much in November?', tools: [
      AiTool(
        name: 'getTotal',
        description: 'total',
        parameters: {'type': 'object', 'properties': {}},
        run: (args) async {
          expect(args['month'], '2026-11');
          return {'total': 4200};
        },
      ),
    ]);
    expect(answer, 'You spent KES 4,200.');
    expect(sent.length, 2);
  });

  test('a bad key gives a readable message', () async {
    final mock = MockClient((_) async => http.Response(jsonEncode({'error': {'message': 'Incorrect API key provided'}}), 401));
    expect(
      () => client(mock).complete('hi'),
      throwsA(isA<AiException>().having((e) => e.message, 'message', contains('OPENAI_API_KEY'))),
    );
  });

  test('missing key explains how to set it up', () async {
    final c = AiClient(config: null, httpClient: MockClient((_) async => http.Response('', 500)));
    // fromEnv falls back to dotenv, which isn't loaded in tests.
    expect(c.isConfigured, isFalse);
    expect(() => c.complete('hi'), throwsA(isA<AiException>()));
  });
}
