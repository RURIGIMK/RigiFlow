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

    test('Groq is preferred, others kept as fallbacks', () {
      final all = AiConfig.allFromEnv({'GEMINI_API_KEY': 'g', 'GROQ_API_KEY': 'q', 'OPENAI_API_KEY': 'o'});
      expect(all.map((c) => c.provider), ['groq', 'openai', 'gemini']);
      expect(all.first.endpoint.toString(), 'https://api.groq.com/openai/v1/chat/completions');
    });

    test('AI_MODEL overrides the model', () {
      expect(AiConfig.fromEnv({'GEMINI_API_KEY': 'g', 'AI_MODEL': 'custom'})!.model, 'custom');
    });
  });

  AiClient client(http.Client mock) =>
      AiClient(configs: AiConfig.allFromEnv({'OPENAI_API_KEY': 'sk-test'}), httpClient: mock);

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
    final c = AiClient(configs: const [], httpClient: MockClient((_) async => http.Response('', 500)));
    expect(c.isConfigured, isFalse);
    expect(() => c.complete('hi'), throwsA(isA<AiException>()));
  });

  test('a slow provider falls through to the next one', () async {
    final hosts = <String>[];
    final mock = MockClient((req) async {
      hosts.add(req.url.host);
      if (req.url.host == 'api.groq.com') {
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      return http.Response(
          jsonEncode({
            'choices': [
              {'message': {'role': 'assistant', 'content': 'Hi from Gemini'}}
            ]
          }),
          200);
    });
    final c = AiClient(
      configs: AiConfig.allFromEnv({'GROQ_API_KEY': 'q', 'GEMINI_API_KEY': 'g'}),
      httpClient: mock,
      requestTimeout: const Duration(milliseconds: 50),
    );
    expect(await c.complete('hi'), 'Hi from Gemini');
    expect(hosts, ['api.groq.com', 'generativelanguage.googleapis.com']);
  });

  test('garbage replies become a readable error, never a crash', () async {
    final mock = MockClient((_) async => http.Response('<html>oops</html>', 200));
    expect(() => client(mock).complete('hi'), throwsA(isA<AiException>()));
  });

  test('tool arguments sent as an object are accepted', () async {
    var n = 0;
    final mock = MockClient((_) async {
      n++;
      final msg = n == 1
          ? {
              'role': 'assistant',
              'tool_calls': [
                {
                  'id': 'c1',
                  'type': 'function',
                  'function': {'name': 't', 'arguments': {'x': 1}}
                }
              ]
            }
          : {'role': 'assistant', 'content': 'done'};
      return http.Response(jsonEncode({'choices': [{'message': msg}]}), 200);
    });
    Map<String, dynamic>? got;
    final out = await client(mock).complete('q', tools: [
      AiTool(name: 't', description: 'd', parameters: {'type': 'object', 'properties': {}}, run: (a) async {
        got = a;
        return {'ok': true};
      }),
    ]);
    expect(out, 'done');
    expect(got, {'x': 1});
  });
}
