import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:http/http.dart' as http;

/// An AI failure with a message written for the person using the app.
class AiException implements Exception {
  final String message;
  AiException(this.message);
  @override
  String toString() => message;
}

/// A tool the model may call: name, description and JSON-schema params.
class AiTool {
  final String name;
  final String description;
  final Map<String, dynamic> parameters;
  final Future<Map<String, dynamic>> Function(Map<String, dynamic> args) run;
  const AiTool({required this.name, required this.description, required this.parameters, required this.run});

  Map<String, dynamic> toJson() => {
        'type': 'function',
        'function': {'name': name, 'description': description, 'parameters': parameters},
      };
}

/// Which AI service to call, picked from keys in `.env`.
class AiConfig {
  final String provider; // 'openai' | 'gemini'
  final String apiKey;
  final String model;
  final Uri endpoint;
  const AiConfig({required this.provider, required this.apiKey, required this.model, required this.endpoint});

  String get label => provider == 'openai' ? 'ChatGPT ($model)' : 'Gemini ($model)';

  /// OPENAI_API_KEY wins when both are set. AI_MODEL overrides the model.
  static AiConfig? fromEnv([Map<String, String>? env]) {
    final e = env ?? (dotenv.isInitialized ? dotenv.env : const <String, String>{});
    String? v(String k) {
      final s = e[k]?.trim();
      return (s == null || s.isEmpty) ? null : s;
    }

    final override = v('AI_MODEL');
    final openai = v('OPENAI_API_KEY');
    if (openai != null) {
      return AiConfig(
        provider: 'openai',
        apiKey: openai,
        model: override ?? 'gpt-6-luna',
        endpoint: Uri.parse('https://api.openai.com/v1/chat/completions'),
      );
    }
    final gemini = v('GEMINI_API_KEY');
    if (gemini != null) {
      // Gemini's OpenAI-compatible endpoint: same request shape, plain
      // API key, no Firebase or App Check involved.
      return AiConfig(
        provider: 'gemini',
        apiKey: gemini,
        model: override ?? 'gemini-3.8-flash',
        endpoint: Uri.parse('https://generativelanguage.googleapis.com/v1beta/openai/chat/completions'),
      );
    }
    return null;
  }
}

/// Minimal chat-completions client with tool calling, for OpenAI or
/// Gemini. The key ships inside the APK, which is fine for a personal,
/// sideloaded app but not for a public release.
class AiClient {
  final AiConfig? config;
  final http.Client _http;
  AiClient({AiConfig? config, http.Client? httpClient})
      : config = config ?? AiConfig.fromEnv(),
        _http = httpClient ?? http.Client();

  bool get isConfigured => config != null;

  static const notConfigured = 'AI isn\'t set up yet. Add OPENAI_API_KEY (ChatGPT) or GEMINI_API_KEY to the .env file '
      'in the project folder, then rebuild the app.';

  /// Sends [prompt] (with an optional [system] message) and returns the
  /// reply, running any [tools] the model asks for, up to 6 rounds.
  Future<String> complete(String prompt, {String? system, List<AiTool> tools = const []}) async {
    final cfg = config;
    if (cfg == null) throw AiException(notConfigured);

    final messages = <Map<String, dynamic>>[
      if (system != null) {'role': 'system', 'content': system},
      {'role': 'user', 'content': prompt},
    ];
    final byName = {for (final t in tools) t.name: t};

    for (var round = 0; round < 7; round++) {
      final body = <String, dynamic>{
        'model': cfg.model,
        'messages': messages,
        if (tools.isNotEmpty) 'tools': [for (final t in tools) t.toJson()],
        // OpenAI's efficient models only call tools with reasoning off.
        if (cfg.provider == 'openai') 'reasoning_effort': 'none',
      };
      final message = await _post(cfg, body);
      final calls = (message['tool_calls'] as List?) ?? const [];
      if (calls.isEmpty || round == 6) {
        final text = (message['content'] as String?)?.trim() ?? '';
        if (text.isEmpty) throw AiException('The AI sent back an empty answer. Try again.');
        return text;
      }
      messages.add(message);
      for (final call in calls.cast<Map<String, dynamic>>()) {
        final fn = call['function'] as Map<String, dynamic>;
        final name = fn['name'] as String;
        Map<String, dynamic> result;
        try {
          final raw = fn['arguments'];
          final args = raw is String && raw.isNotEmpty ? jsonDecode(raw) as Map<String, dynamic> : <String, dynamic>{};
          final tool = byName[name];
          result = tool == null ? {'error': 'Unknown tool $name'} : await tool.run(args);
        } catch (e) {
          result = {'error': '$e'};
        }
        messages.add({'role': 'tool', 'tool_call_id': call['id'], 'content': jsonEncode(result)});
      }
    }
    throw AiException('The AI took too many steps. Try a simpler question.');
  }

  Future<Map<String, dynamic>> _post(AiConfig cfg, Map<String, dynamic> body) async {
    final http.Response res;
    try {
      res = await _http
          .post(cfg.endpoint,
              headers: {'Authorization': 'Bearer ${cfg.apiKey}', 'Content-Type': 'application/json'},
              body: jsonEncode(body))
          .timeout(const Duration(seconds: 60));
    } on SocketException {
      throw AiException('No internet connection. Connect and try again.');
    } on TimeoutException {
      throw AiException('The AI took too long to answer. Try again.');
    } on http.ClientException {
      throw AiException('Couldn\'t reach the AI service. Check your connection.');
    }
    if (res.statusCode != 200) throw AiException(describeHttpError(cfg, res.statusCode, res.body));
    final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
    final choices = json['choices'] as List?;
    if (choices == null || choices.isEmpty) throw AiException('The AI sent back an empty answer. Try again.');
    return (choices.first as Map<String, dynamic>)['message'] as Map<String, dynamic>;
  }

  static String describeHttpError(AiConfig cfg, int status, String body) {
    String detail = '';
    try {
      final j = jsonDecode(body);
      final err = j is List ? j.first['error'] : j['error'];
      detail = (err is Map ? err['message'] : err)?.toString() ?? '';
    } catch (_) {}
    final service = cfg.provider == 'openai' ? 'OpenAI' : 'Gemini';
    final keyName = cfg.provider == 'openai' ? 'OPENAI_API_KEY' : 'GEMINI_API_KEY';
    final l = detail.toLowerCase();
    if (status == 401 || status == 403 || l.contains('api key not valid') || l.contains('incorrect api key')) {
      return '$service rejected the API key. Check $keyName in .env and rebuild.';
    }
    if (status == 429) {
      return l.contains('quota') || l.contains('billing')
          ? '$service says the account is out of credit or quota. Check billing on the $service dashboard.'
          : 'Too many AI requests right now. Wait a minute and try again.';
    }
    if (status == 404 || (l.contains('model') && (l.contains('not found') || l.contains('does not exist')))) {
      return '$service doesn\'t recognise the model "${cfg.model}". Set AI_MODEL in .env to a current model.';
    }
    if (status >= 500) return '$service is having trouble right now. Try again shortly.';
    return '$service error ($status)${detail.isEmpty ? '' : ': $detail'}';
  }
}
