import 'dart:async';
import 'dart:io';

import 'package:firebase_ai/firebase_ai.dart';
import 'package:firebase_app_check/firebase_app_check.dart';

/// An AI failure with a message written for the person using the app.
class GeminiException implements Exception {
  final String message;

  /// The underlying error, for Settings → Check AI connection.
  final String? detail;
  GeminiException(this.message, {this.detail});
  @override
  String toString() => message;
}

/// One result line from [GeminiService.diagnose].
class AiCheckStep {
  final String label;
  final bool ok;
  final String detail;
  const AiCheckStep(this.label, this.ok, this.detail);
}

class GeminiService {
  static final GeminiService _instance = GeminiService._internal();
  factory GeminiService() => _instance;
  GeminiService._internal();

  /// Tried in order. If Google retires or renames the first, requests
  /// fall through to the next instead of failing.
  static const models = ['gemini-3.8-flash', 'gemini-3.6-flash', 'gemini-3.5-flash-lite'];
  int _modelIndex = 0;

  String get currentModel => models[_modelIndex];

  /// App Check must be passed explicitly: firebase_ai does not pick up
  /// the activated instance on its own, and Firebase now enforces App
  /// Check for AI Logic on every project.
  GenerativeModel getModel({List<Tool>? tools, Content? systemInstruction}) {
    final ai = FirebaseAI.googleAI(appCheck: FirebaseAppCheck.instance);
    return ai.generativeModel(model: currentModel, tools: tools, systemInstruction: systemInstruction);
  }

  /// Runs [call] with the current model, moving down [models] when the
  /// model itself is unavailable. Every failure becomes a [GeminiException]
  /// with a readable message.
  Future<T> run<T>(Future<T> Function(GenerativeModel Function({List<Tool>? tools, Content? systemInstruction}) model) call) async {
    while (true) {
      try {
        return await call(getModel).timeout(const Duration(seconds: 45));
      } catch (e) {
        if (isModelUnavailable(e) && _modelIndex < models.length - 1) {
          _modelIndex++;
          continue;
        }
        if (e is GeminiException) rethrow;
        throw GeminiException(describe(e), detail: '$e');
      }
    }
  }

  Future<String> generateText(String prompt) => run((model) async {
        final response = await model().generateContent([Content.text(prompt)]);
        final text = response.text;
        if (text == null || text.trim().isEmpty) {
          throw GeminiException('Gemini sent back an empty answer. Try again.');
        }
        return text.trim();
      });

  static bool isModelUnavailable(Object e) {
    final s = '$e'.toLowerCase();
    return s.contains('not found for api version') ||
        (s.contains('model') && (s.contains('not found') || s.contains('not supported') || s.contains('404')));
  }

  /// Turns SDK and HTTP errors into something a person can act on.
  static String describe(Object e) {
    final s = '$e';
    final l = s.toLowerCase();
    if (l.contains('has not been used in project') || l.contains('is disabled')) {
      return 'AI isn\'t switched on for this Firebase project yet. In the Firebase console open AI Logic and press Get started.';
    }
    if (l.contains('app check') || l.contains('appcheck') || l.contains('app attestation') || l.contains('firebase-app-check')) {
      return 'Firebase blocked the request because this phone isn\'t trusted yet (App Check). '
          'Open Settings → Check AI connection for the fix.';
    }
    if (l.contains('quota') || l.contains('resource_exhausted') || l.contains('429')) {
      return 'The free AI quota is used up for now. Try again in a minute, or tomorrow if it keeps happening.';
    }
    if (e is UnsupportedUserLocation) {
      return 'Gemini isn\'t available in this region.';
    }
    if (l.contains('permission_denied') || l.contains('403') || l.contains('unauthenticated') || l.contains('401')) {
      return 'Firebase refused the AI request (permission denied). Open Settings → Check AI connection to see which step fails.';
    }
    if (e is SocketException || e is TimeoutException || l.contains('failed host lookup') || l.contains('timed out')) {
      return 'Couldn\'t reach Gemini. Check your internet connection and try again.';
    }
    if (l.contains('safety') || l.contains('blocked')) {
      return 'Gemini declined to answer that one. Try rephrasing.';
    }
    return 'The AI request failed. Open Settings → Check AI connection for details.';
  }

  /// Step-by-step check used by Settings, so a failure points at the
  /// exact piece to fix: App Check token first, then a tiny request.
  Future<List<AiCheckStep>> diagnose() async {
    final steps = <AiCheckStep>[];
    try {
      final token = await FirebaseAppCheck.instance.getToken(true).timeout(const Duration(seconds: 20));
      steps.add(AiCheckStep('App Check token', token != null && token.isNotEmpty,
          token == null ? 'No token returned.' : 'This phone is trusted.'));
    } catch (e) {
      steps.add(AiCheckStep('App Check token', false, '$e'));
      return steps;
    }
    try {
      final reply = await run((model) async {
        final r = await model().generateContent([Content.text('Reply with the single word OK.')]);
        return r.text?.trim() ?? '';
      });
      steps.add(AiCheckStep('Gemini ($currentModel)', reply.isNotEmpty, reply.isEmpty ? 'Empty reply.' : 'Working.'));
    } on GeminiException catch (e) {
      steps.add(AiCheckStep('Gemini ($currentModel)', false, '${e.message}\n\n${e.detail ?? ''}'.trim()));
    }
    return steps;
  }
}
