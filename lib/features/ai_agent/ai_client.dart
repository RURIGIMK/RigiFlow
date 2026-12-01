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

/// One AI service to call, built from keys in `.env`.
class AiConfig {
  final String provider; // 'groq' | 'openai' | 'gemini'
  final String apiKey;
  final String model;
  final Uri endpoint;
  const AiConfig({required this.provider, required this.apiKey, required this.model, required this.endpoint});

  String get service => switch (provider) { 'groq' => 'Groq', 'openai' => 'ChatGPT', _ => 'Gemini' };
  String get keyName => switch (provider) { 'groq' => 'GROQ_API_KEY', 'openai' => 'OPENAI_API_KEY', _ => 'GEMINI_API_KEY' };
  String get label => '$service ($model)';

  /// Every provider with a key, fastest first: Groq, then ChatGPT, then
  /// Gemini. Requests fall through to the next one if a provider is slow
  /// or down. AI_MODEL overrides the model of the first provider only.
  static List<AiConfig> allFromEnv([Map<String, String>? env]) {
    final e = env ?? (dotenv.isInitialized ? dotenv.env : const <String, String>{});
    String? v(String k) {
      final s = e[k]?.trim();
      return (s == null || s.isEmpty) ? null : s;
    }

    final out = <AiConfig>[];
    final groq = v('GROQ_API_KEY');
    if (groq != null) {
      out.add(AiConfig(
        provider: 'groq',
        apiKey: groq,
        model: 'llama-3.3-70b-versatile',
        endpoint: Uri.parse('https://api.groq.com/openai/v1/chat/completions'),
      ));
    }
    final openai = v('OPENAI_API_KEY');
    if (openai != null) {
      out.add(AiConfig(
        provider: 'openai',
        apiKey: openai,
        model: 'gpt-6-luna',
        endpoint: Uri.parse('https://api.openai.com/v1/chat/completions'),
      ));
    }
    final gemini = v('GEMINI_API_KEY');
    if (gemini != null) {
      out.add(AiConfig(
        provider: 'gemini',
        apiKey: gemini,
        model: 'gemini-3.8-flash',
        endpoint: Uri.parse('https://generativelanguage.googleapis.com/v1beta/openai/chat/completions'),
      ));
    }
    final override = v('AI_MODEL');
    if (override != null && out.isNotEmpty) {
      final f = out.first;
      out[0] = AiConfig(provider: f.provider, apiKey: f.apiKey, model: override, endpoint: f.endpoint);
    }
    return out;
  }

  /// The provider tried first, or null when no key is set.
  static AiConfig? fromEnv([Map<String, String>? env]) {
    final all = allFromEnv(env);
    return all.isEmpty ? null : all.first;
  }
}

/// A failure where trying another provider might help (slow, down,
/// rate-limited, bad key or unknown model on that provider).
class _ProviderFailure implements Exception {
  final String message;
  _ProviderFailure(this.message);
}

/// Minimal chat-completions client with tool calling, for Groq,
/// OpenAI or Gemini. Keys ship inside the APK, which is fine for a
/// personal, sideloaded app but not for a public release.
class AiClient {
  final List<AiConfig> configs;
  final http.Client _http;
  final Duration requestTimeout;
  AiClient({List<AiConfig>? configs, http.Client? httpClient, this.requestTimeout = const Duration(seconds: 25)})
      : configs = configs ?? AiConfig.allFromEnv(),
        _http = httpClient ?? http.Client();

  bool get isConfigured => configs.isNotEmpty;

  static const notConfigured = 'AI isn\'t set up yet. Add GROQ_API_KEY (free, from console.groq.com) to the .env file '
      'in the project folder, then rebuild the app.';

  /// Sends [prompt] (with an optional [system] message) and returns the
  /// reply, running any [tools] the model asks for. Tries each configured
  /// provider in turn. Never throws anything but [AiException].
  Future<String> complete(String prompt, {String? system, List<AiTool> tools = const []}) async {
    if (configs.isEmpty) throw AiException(notConfigured);
    final failures = <String>[];
    for (final cfg in configs) {
      try {
        return await _completeWith(cfg, prompt, system, tools);
      } on _ProviderFailure catch (f) {
        failures.add(f.message);
      } on AiException {
        rethrow;
      } catch (e) {
        failures.add('${cfg.service}: unexpected error ($e)');
      }
    }
    throw AiException(failures.length == 1 ? failures.first : failures.join('\n'));
  }

  Future<String> _completeWith(AiConfig cfg, String prompt, String? system, List<AiTool> tools) async {
    final messages = <Map<String, dynamic>>[
      if (system != null) {'role': 'system', 'content': system},
      {'role': 'user', 'content': prompt},
    ];
    final byName = {for (final t in tools) t.name: t};

    for (var round = 0; round < 7; round++) {
      final body = <String, dynamic>{
        'model': cfg.model,
        'messages': messages,
        if (tools.isNotEmpty && round < 6) 'tools': [for (final t in tools) t.toJson()],
        // OpenAI's efficient models only call tools with reasoning off.
        if (cfg.provider == 'openai') 'reasoning_effort': 'none',
      };
      final message = await _post(cfg, body);
      final calls = (message['tool_calls'] as List?) ?? const [];
      if (calls.isEmpty) {
        final content = message['content'];
        final text = (content is String ? content : '').trim();
        if (text.isEmpty) throw _ProviderFailure('${cfg.service} sent back an empty answer.');
        return text;
      }
      messages.add({
        'role': 'assistant',
        'content': message['content'],
        'tool_calls': calls,
      });
      for (final call in calls.whereType<Map>()) {
        final fn = (call['function'] as Map?) ?? const {};
        final name = '${fn['name']}';
        Map<String, dynamic> result;
        try {
          final raw = fn['arguments'];
          final args = raw is Map
              ? Map<String, dynamic>.from(raw)
              : (raw is String && raw.trim().isNotEmpty ? Map<String, dynamic>.from(jsonDecode(raw) as Map) : <String, dynamic>{});
          final tool = byName[name];
          result = tool == null ? {'error': 'Unknown tool $name'} : await tool.run(args);
        } catch (e) {
          result = {'error': '$e'};
        }
        messages.add({'role': 'tool', 'tool_call_id': call['id'], 'name': name, 'content': jsonEncode(result)});
      }
    }
    throw _ProviderFailure('${cfg.service} took too many steps to answer.');
  }

  Future<Map<String, dynamic>> _post(AiConfig cfg, Map<String, dynamic> body) async {
    final http.Response res;
    try {
      res = await _http
          .post(cfg.endpoint,
              headers: {'Authorization': 'Bearer ${cfg.apiKey}', 'Content-Type': 'application/json'},
              body: jsonEncode(body))
          .timeout(requestTimeout);
    } on SocketException {
      throw AiException('No internet connection. Connect and try again.');
    } on TimeoutException {
      throw _ProviderFailure('${cfg.service} took too long to answer.');
    } on http.ClientException {
      throw _ProviderFailure('Couldn\'t reach ${cfg.service}.');
    }
    if (res.statusCode != 200) throw _ProviderFailure(describeHttpError(cfg, res.statusCode, res.body));
    try {
      final json = jsonDecode(utf8.decode(res.bodyBytes)) as Map<String, dynamic>;
      final choices = json['choices'] as List?;
      if (choices == null || choices.isEmpty) throw const FormatException('no choices');
      return Map<String, dynamic>.from((choices.first as Map)['message'] as Map);
    } catch (_) {
      throw _ProviderFailure('${cfg.service} sent a reply RigiFlow couldn\'t read.');
    }
  }

  static String describeHttpError(AiConfig cfg, int status, String body) {
    String detail = '';
    try {
      final j = jsonDecode(body);
      final err = j is List ? j.first['error'] : j['error'];
      detail = (err is Map ? err['message'] : err)?.toString() ?? '';
    } catch (_) {}
    final service = cfg.service;
    final l = detail.toLowerCase();
    if (status == 401 || status == 403 || l.contains('api key not valid') || l.contains('invalid api key') || l.contains('incorrect api key')) {
      return '$service rejected the API key. Check ${cfg.keyName} in .env and rebuild.';
    }
    if (status == 429) {
      return l.contains('quota') || l.contains('billing') || l.contains('credit')
          ? '$service says the account is out of credit or quota.'
          : '$service is rate-limiting requests. Wait a minute and try again.';
    }
    if (status == 404 || (l.contains('model') && (l.contains('not found') || l.contains('does not exist') || l.contains('decommissioned')))) {
      return '$service doesn\'t recognise the model "${cfg.model}". Set AI_MODEL in .env to a current model.';
    }
    if (status >= 500) return '$service is having trouble right now.';
    return '$service error ($status)${detail.isEmpty ? '' : ': $detail'}';
  }
}
