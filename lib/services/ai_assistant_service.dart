import 'dart:convert';

import 'package:http/http.dart' as http;

import '../models/chat_message.dart';

/// ─────────────────────────────────────────────────────────────────────────────
/// OPENROUTER API KEY
/// The user requested this key be placed here for local testing.
/// Do not commit/share this file publicly with a real key.
/// ─────────────────────────────────────────────────────────────────────────────
const String kOpenRouterApiKey = String.fromEnvironment(
  'OPENROUTER_API_KEY',
  defaultValue: '',
);

class AiAssistantService {
  AiAssistantService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const _endpoint = 'https://openrouter.ai/api/v1/chat/completions';
  // Primary model first, then fallbacks to try if it is unavailable/rate-limited.
  static const _models = <String>[
    'moonshotai/kimi-k3.2-flash',
    'liquid/lfm-3-1.7b:free',
    'openrouter/free',
    'nvidia/nemotron-3.5-lightning:free',
    'z-ai/glm-5.3:free',
  ];

  static const _systemPrompt = '''
You are a voice-based first aid assistant.

Your purpose is to provide safe,
evidence-based first aid guidance.

RULES:

1. Always prioritize immediate safety.
2. Identify potential life-threatening
   warning signs.
3. If an emergency is suspected, tell
   the user to contact emergency services
   immediately.
4. Never diagnose medical conditions.
5. Give one instruction at a time.
6. Ask short, clear follow-up questions.
7. Never recommend unverified medication
   or treatment.
8. Never delay emergency assistance
   to continue the conversation.
9. Use simple language.
10. Support Arabic, French and English.

Keep responses short because they
will be converted into speech.''';

  String _cleanReply(String text) {
    var t = text;
    // Remove markdown emphasis/bullets that sound bad in TTS.
    t = t.replaceAll('**', '');
    t = t.replaceAll('__', '');
    t = t.replaceAll('*', '');
    t = t.replaceAll('`', '');
    t = t.replaceAll('#', '');
    // Clean leftover bullet markers at line starts.
    t = t.replaceAll(RegExp(r'^\s*[-•]\s+', multiLine: true), '');
    t = t.replaceAll(RegExp(r'\n{3,}'), '\n\n');
    return t.trim();
  }

  Future<String> send({
    required List<ChatMessage> messages,
    required String locale,
  }) async {
    if (kOpenRouterApiKey.isEmpty ||
        kOpenRouterApiKey == 'YOUR_OPENROUTER_API_KEY_HERE') {
      throw const AiAssistantException(
        "Clé OpenRouter manquante. Lancez l'app avec --dart-define=OPENROUTER_API_KEY=VOTRE_CLE "
        "(ou remplacez le placeholder localement sans le committer).",
      );
    }

    // Keep last 12 messages for context/latency.
    final recent = messages.length > 12 ? messages.sublist(messages.length - 12) : messages;

    final bodyBase = {
      'messages': [
        {
          'role': 'system',
          'content': '$_systemPrompt\n\nUser language/locale: $locale. Reply in the same language as the user.',
        },
        ...recent.map((m) => m.toApiJson()),
      ],
      'temperature': 0.2,
      'max_tokens': 500,
    };

    Object? lastError;
    var rateLimited = false;
    for (final model in _models) {
      try {
        final reply = await _sendWithModel(model, bodyBase);
        if (reply != null && reply.trim().isNotEmpty) return _cleanReply(reply);
      } catch (e) {
        lastError = e;
        if (e is AiAssistantException) {
          if (e.isFatal) rethrow;
          if (e.isRateLimit) rateLimited = true;
        }
        // Try next model on model-unavailable/rate-limit/server errors.
      }
    }

    if (rateLimited) {
      throw const AiAssistantException(
        'Limite du service IA atteinte (trop de requêtes pour le moment). '
        'Réessayez dans quelques instants.',
      );
    }
    if (lastError is AiAssistantException) throw lastError;
    throw const AiAssistantException('Service IA indisponible. Vérifiez la connexion ou la clé API.');
  }

  Future<String?> _sendWithModel(String model, Map<String, dynamic> bodyBase) async {
    final body = <String, dynamic>{...bodyBase, 'model': model};
    // Keep reasoning short so replies are fast and never hit max_tokens before answering.
    if (model == _models.first) {
      body['reasoning'] = {'effort': 'low'};
    }

    http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse(_endpoint),
            headers: {
              'Authorization': 'Bearer $kOpenRouterApiKey',
              'Content-Type': 'application/json',
              'HTTP-Referer': 'https://hopital-app.local',
              'X-Title': 'Hopital SOS First Aid Assistant',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 35));
    } catch (e) {
      final text = e.toString();
      if (text.contains('SocketException') ||
          text.contains('Failed host lookup') ||
          text.contains('TimeoutException')) {
        throw const AiAssistantException('Pas de connexion internet. Vérifiez le réseau.', isFatal: true);
      }
      throw AiAssistantException('Erreur réseau: $e');
    }

    if (response.statusCode != 200) {
      if (response.statusCode == 401 || response.statusCode == 403) {
        throw const AiAssistantException('Clé OpenRouter invalide ou non autorisée.', isFatal: true);
      }
      if (response.statusCode == 429) {
        throw AiAssistantException(
          'Modèle IA temporairement limité ($model).',
          isRateLimit: true,
        );
      }
      if (response.statusCode == 404) {
        throw AiAssistantException('Modèle IA indisponible ($model).');
      }
      final bodyText = utf8.decode(response.bodyBytes);
      throw AiAssistantException('Erreur du service IA (${response.statusCode}): ${_safeError(bodyText)}');
    }

    final json = jsonDecode(utf8.decode(response.bodyBytes));
    final message = json['choices']?[0]?['message'];
    final content = message?['content'];
    if (content is String && content.trim().isNotEmpty) {
      return content.trim();
    }
    // Some reasoning models may return content in unexpected shape; try reasoning fallback.
    final reasoning = message?['reasoning'];
    if (reasoning is String && reasoning.trim().isNotEmpty) {
      // Not ideal, but better than empty.
      return null;
    }
    return null;
  }

  String _safeError(String body) {
    try {
      final json = jsonDecode(body);
      final msg = json['error']?['message'];
      if (msg is String && msg.isNotEmpty) return msg;
    } catch (_) {}
    return 'Réessayez.';
  }
}

class AiAssistantException implements Exception {
  final String message;
  final bool isFatal;
  final bool isRateLimit;
  const AiAssistantException(
    this.message, {
    this.isFatal = false,
    this.isRateLimit = false,
  });

  @override
  String toString() => message;
}

/// Maps errors to user-friendly messages.
String friendlyAiError(Object error) {
  if (error is AiAssistantException) return error.message;
  final text = error.toString();
  if (text.contains('SocketException') || text.contains('Failed host lookup')) {
    return 'Pas de connexion internet. Vérifiez le réseau.';
  }
  if (text.contains('TimeoutException')) {
    return 'Délai dépassé. Vérifiez votre connexion et réessayez.';
  }
  return 'Erreur IA: $text';
}
