import 'dart:convert';

import '../../config/app_config.dart';
import '../frigo_api.dart';
import 'llm_client.dart';

class ProxyClient implements LlmClient {
  ProxyClient(this._api, this._provider);

  final FrigoApi _api;
  final AiProvider _provider;

  @override
  String get name => _provider.label;

  @override
  bool get supportsVision => _provider == AiProvider.gemini;

  Future<String> _request(Map<String, Object> body, Duration? timeout) async {
    final result = await _api.post(
      supportsVision ? '/v1/vision' : '/v1/text',
      body,
      timeout: timeout ?? AppConfig.aiTimeout,
    );
    final text = result['text'];
    if (text is String && text.trim().isNotEmpty) return text.trim();
    throw const LlmException('Empty reply.');
  }

  @override
  Future<String> generateText({
    required String prompt,
    String? systemInstruction,
    List<Map<String, String>> history = const [],
    Duration? timeout,
  }) => _request({
    'format': 'text',
    'prompt': prompt,
    'system': ?systemInstruction,
    'history': history.length > 20
        ? history.sublist(history.length - 20)
        : history,
  }, timeout);

  @override
  Future<Object> generateJson({
    required String prompt,
    List<int>? imageBytes,
    String imageMime = 'image/jpeg',
    Duration? timeout,
  }) async {
    final text = await _request({
      'format': 'json',
      'prompt': prompt,
      if (supportsVision && imageBytes != null) ...{
        'image': base64Encode(imageBytes),
        'mime': imageMime,
      },
    }, timeout);

    // Some replies wrap the object or list in a markdown fence.
    final start = text.indexOf(RegExp(r'[\[{]'));
    final end = text.lastIndexOf(RegExp(r'[\]}]'));
    if (start >= 0 && end > start) {
      try {
        return jsonDecode(text.substring(start, end + 1)) as Object;
      } on FormatException {
        // Keep receipt text out of diagnostics.
      }
    }
    throw const LlmException('Invalid structured reply.');
  }
}
