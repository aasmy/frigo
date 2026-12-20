import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:pantry_ai/core/services/ai/llm_ai_service.dart';
import 'package:pantry_ai/core/services/ai/llm_client.dart';
import 'package:pantry_ai/core/services/ai/mock_ai_service.dart';
import 'package:pantry_ai/core/services/ai/proxy_client.dart';
import 'package:pantry_ai/core/services/frigo_api.dart';
import 'package:pantry_ai/core/services/local_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const origin = 'https://api.example.org';
  const id = '705656e8-81f4-44d0-8f41-787b11f4f7aa';
  final requests = <http.Request>[];

  ProxyClient client({bool vision = true, int status = 200}) {
    final httpClient = MockClient((request) async {
      requests.add(request);
      return http.Response.bytes(
        utf8.encode(jsonEncode({'text': 'Answer: {"food":"café"}'})),
        status,
      );
    });
    return ProxyClient(
      FrigoApi(Uri.parse(origin), id, httpClient),
      vision ? AiProvider.gemini : AiProvider.huggingFace,
    );
  }

  setUp(requests.clear);

  test('joining OCR fragments never causes an extra photo upload', () async {
    final folder = await Directory.systemTemp.createTemp('text-receipt-');
    addTearDown(() => folder.delete(recursive: true));
    final photo = await File(
      '${folder.path}/input.jpg',
    ).writeAsBytes([1, 2, 3]);
    final reader = LlmAiService(
      client: client(status: 503),
      fallback: MockAiService(latency: Duration.zero),
    );
    final original = List.filled(5, 'ORGANIC MILK 1L CARTON\n4.90').join('\n');
    final aligned = original.replaceAll('CARTON\n', 'CARTON ');
    final result = await reader.parseReceipt(
      ocrText: original,
      alignedText: aligned,
      imagePath: photo.path,
    );
    final body = jsonDecode(requests.single.body);
    expect(body['image'], isNull);
    expect(body['prompt'], endsWith(aligned));
    expect(result.receipt.pricedItemCount, 5);
    expect(result.receipt.rawOcrText, original);
  });

  test('only accepts a public HTTPS origin without credentials', () {
    for (final value in [
      '',
      'http://example.org',
      'https://',
      'https://a:b@host',
      '$origin/api',
      '$origin#token',
      '$origin?key=value',
    ]) {
      expect(FrigoApi.parseOrigin(value), isNull);
    }
    expect(FrigoApi.parseOrigin(origin), Uri.parse(origin));
  });

  test('installation id survives a store restart', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final first = LocalStore(prefs).installId;
    expect(first, hasLength(36));
    await prefs.reload();
    expect(LocalStore(prefs).installId, first);
  });

  test('structured text stays text-only and handles Unicode replies', () async {
    final result = await client().generateJson(prompt: 'milk 3.50');
    expect(result, {'food': 'café'});
    final req = requests.single;
    expect(req.url.toString(), '$origin/v1/vision');
    expect(req.headers['X-Frigo-Install'], id);
    expect(req.headers.containsKey('Authorization'), isFalse);
    expect(req.followRedirects, isFalse);
    expect(jsonDecode(req.body), {'format': 'json', 'prompt': 'milk 3.50'});
  });

  test('only the vision endpoint can receive a photo', () async {
    for (final vision in [false, true]) {
      await client(
        vision: vision,
      ).generateJson(prompt: 'short', imageBytes: [1, 2, 3]);
      final body = jsonDecode(requests.last.body) as Map;
      expect(body['image'], vision ? 'AQID' : null);
      expect(body['mime'], vision ? 'image/jpeg' : null);
    }
  });

  test(
    'keeps recent chat history and system context within server bounds',
    () async {
      final reply = await client(vision: false).generateText(
        prompt: 'dinner?',
        systemInstruction: 'kitchen',
        history: List.generate(22, (i) => {'role': 'user', 'text': '$i'}),
      );
      final body = jsonDecode(requests.single.body);
      expect(requests.single.url.path, '/v1/text');
      expect(body['system'], 'kitchen');
      expect(body['history'], hasLength(20));
      expect(body['history'][0]['text'], '2');
      expect(reply.text, contains('café'));
      expect(reply.metered, isTrue);
    },
  );

  test('long multilingual chats keep only complete pairs that fit', () async {
    final history = [
      {'role': 'user', 'text': 'old question'},
      {'role': 'model', 'text': 'م' * 18000},
      {'role': 'user', 'text': 'new question'},
      {'role': 'model', 'text': 'ن' * 14000},
      {'role': 'user', 'text': 'last question'},
      {'role': 'model', 'text': 'okay'},
    ];
    final kitchen = 'a\n' * 2000;
    await client(vision: false).generateText(
      prompt: 'Dinner?',
      systemInstruction: kitchen,
      history: history,
    );
    final request = requests.single;
    final body = jsonDecode(utf8.decode(request.bodyBytes));
    expect(request.bodyBytes.length, lessThanOrEqualTo(64 * 1024));
    expect(body['prompt'], 'Dinner?');
    expect(body['system'], kitchen);
    expect(body['history'], history.sublist(2));
    expect(history, hasLength(6));
  });

  test('an oversized last reply never leaves an orphan question', () async {
    await client(vision: false).generateText(
      prompt: 'Next',
      history: [
        {'role': 'user', 'text': 'question'},
        {'role': 'model', 'text': '"' * 33000},
      ],
    );
    final body = jsonDecode(requests.single.body);
    expect(body['history'], isEmpty);
    expect(body['prompt'], 'Next');
  });

  test('receipt photos are only attached when local OCR is thin', () async {
    final api = FrigoApi(
      Uri.parse(origin),
      id,
      MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode({
            'text': jsonEncode({
              'items': [
                {'name': 'Apples'},
              ],
            }),
          }),
          200,
        );
      }),
    );
    final service = LlmAiService(
      client: ProxyClient(api, AiProvider.gemini),
      fallback: MockAiService(latency: Duration.zero),
    );
    const fixture = 'assets/logo/frigo_mark.png';
    final legible = List.filled(10, 'APPLES 1 kg  3.50').join('\n');
    await service.parseReceipt(ocrText: legible, imagePath: fixture);
    expect(jsonDecode(requests.single.body)['image'], isNull);
    await service.parseReceipt(ocrText: 'blur', imagePath: fixture);
    final body = jsonDecode(requests.last.body);
    expect(body['mime'], 'image/png');
    expect(body['image'], isNotEmpty);
  });

  test('rate limit errors omit the upstream response', () async {
    await expectLater(
      client(status: 429).generateText(prompt: 'hello'),
      throwsA(
        isA<ApiException>().having((e) => e.message, 'message', 'HTTP 429'),
      ),
    );
  });
}
