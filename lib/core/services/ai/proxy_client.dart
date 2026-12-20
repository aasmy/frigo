import 'dart:convert';

import '../../config/app_config.dart';
import '../frigo_api.dart';
import 'llm_client.dart';
import 'reply_quality.dart';

class ProxyClient implements LlmClient {
  ProxyClient(this._api, this._provider);

  final FrigoApi _api;
  final AiProvider _provider;

  @override
  String get name => _provider.label;

  @override
  bool get supportsVision => _provider.supportsVision;

  Future<TextReply> _request(
    Map<String, Object> body,
    Duration? timeout,
  ) async {
    final result = await _api.post(
      supportsVision ? '/v1/vision' : '/v1/text',
      body,
      timeout: timeout ?? AppConfig.aiTimeout,
    );
    if (result['complete'] == false) {
      throw const LlmException('Incomplete reply.');
    }
    if (body['format'] == 'text' && result['lookup'] == true) {
      throw const LocalLookupRequired();
    }
    final text = result['text'];
    if (text is! String || text.trim().isEmpty) {
      throw const LlmException('Empty reply.');
    }
    if (body['format'] == 'text' && hasReplyLoop(text)) {
      throw const LlmException('Repetitive reply.');
    }
    return (text: text.trim(), metered: result['unmetered'] != true);
  }

  @override
  Future<TextReply> generateText({
    required String prompt,
    String? systemInstruction,
    List<Map<String, String>> history = const [],
    Duration? timeout,
  }) {
    final recent = <Map<String, String>>[];
    final body = <String, Object>{
      'format': 'text',
      'prompt': prompt,
      'system': ?systemInstruction,
      'history': recent,
    };
    // The text endpoint limits the whole encoded request to 64 KiB.
    // Keep the newest complete exchanges, including JSON escaping in the cost.
    var remaining = 64 * 1024 - utf8.encode(jsonEncode(body)).length;
    for (var end = history.length; end >= 2 && recent.length < 20; end -= 2) {
      final pair = history.sublist(end - 2, end);
      // The array brackets are already counted. Further pairs need a comma.
      final size =
          utf8.encode(jsonEncode(pair)).length - 2 + (recent.isEmpty ? 0 : 1);
      if (size > remaining) break;
      recent.insertAll(0, pair);
      remaining -= size;
    }
    return _request(body, timeout);
  }

  @override
  Future<Object> generateJson({
    required String prompt,
    List<int>? imageBytes,
    String imageMime = 'image/jpeg',
    Duration? timeout,
  }) async {
    final response = await _request({
      'format': 'json',
      'prompt': prompt,
      if (supportsVision && imageBytes != null) ...{
        'image': base64Encode(imageBytes),
        'mime': imageMime,
      },
    }, timeout);

    // Some replies wrap the object or list in a markdown fence.
    final text = response.text;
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
