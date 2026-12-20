import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import '../config/app_config.dart';
import '../repositories/preferences_repository.dart';
import '../services/ai/ai_service.dart';
import '../services/ai/llm_ai_service.dart';
import '../services/ai/llm_client.dart';
import '../services/ai/mock_ai_service.dart';
import '../services/ai/proxy_client.dart';
import '../services/frigo_api.dart';
import '../services/local_store.dart';
import '../services/ocr/mlkit_ocr_service.dart';
import '../services/ocr/mock_ocr_service.dart';
import '../services/ocr/ocr_service.dart';
import '../services/recipes/recipe_api_service.dart';

/// Overridden in `main()` once [SharedPreferences] has loaded.
final localStoreProvider = Provider<LocalStore>(
  (ref) => throw StateError('localStoreProvider must be overridden in main()'),
);

/// Real on-device OCR on mobile; canned sample text elsewhere (tests, web,
/// desktop) so the flow always works.
final ocrServiceProvider = Provider<OcrService>((ref) {
  if (!kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS)) {
    final service = MlKitOcrService();
    ref.onDispose(service.dispose);
    return service;
  }
  return MockOcrService();
});

// Web previews run locally. Only mobile builds contact the server.
final _origin = kIsWeb ? null : FrigoApi.parseOrigin(AppConfig.apiOrigin);

bool providerConfigured(AiProvider provider) => switch (provider) {
  AiProvider.offline => true,
  AiProvider.gemini => AppConfig.aiEnabled && _origin != null,
  AiProvider.huggingFace =>
    AppConfig.aiEnabled && _origin != null && AppConfig.textProviderEnabled,
};

bool get hasHostedProvider => AiProvider.values.any(
  (p) => p != AiProvider.offline && providerConfigured(p),
);

final apiProvider = Provider<FrigoApi?>((ref) {
  final origin = _origin;
  if (origin == null) return null;
  final client = http.Client();
  ref.onDispose(client.close);
  return FrigoApi(origin, ref.watch(localStoreProvider).installId, client);
});

final llmClientProvider = Provider<LlmClient?>((ref) {
  final choice = ref.watch(preferencesProvider.select((p) => p.aiProvider));
  if (choice == AiProvider.offline || !providerConfigured(choice)) return null;
  final api = ref.watch(apiProvider);
  return api == null ? null : ProxyClient(api, choice);
});

final recipeLibraryProvider = Provider<RecipeApiService>((ref) {
  const preview = bool.fromEnvironment('FRIGO_RECIPE_PREVIEW');
  if (preview && kIsWeb) {
    final client = http.Client();
    ref.onDispose(client.close);
    return RecipeApiService(client);
  }
  const enabled = bool.fromEnvironment('FRIGO_RECIPES_ENABLED');
  return RecipeApiService.hosted(enabled ? ref.watch(apiProvider) : null);
});

final localAiProvider = Provider<AiService>(
  (ref) => MockAiService(recipeLibrary: ref.watch(recipeLibraryProvider)),
);

/// The four AI tasks. Always backed by the offline pipeline, with the selected
/// LLM layered on top when one is available.
final aiServiceProvider = Provider<AiService>((ref) {
  final offline = ref.watch(localAiProvider);
  final client = ref.watch(llmClientProvider);
  if (client == null) return offline;
  return LlmAiService(client: client, fallback: offline);
});

/// Only the dedicated loopback build can use unmetered local inference.
final localChatPreviewProvider = Provider<bool>(
  (ref) =>
      kIsWeb &&
      const bool.fromEnvironment('FRIGO_LOCAL_CHAT') &&
      Uri.base.origin == 'http://127.0.0.1:8481',
);

/// Free-form chat needs a client. Quick answers run entirely on device.
final assistantClientProvider = Provider<LlmClient?>((ref) {
  // Local, opt-in chat experiment. Structured calls keep their own client.
  const preview = bool.fromEnvironment('FRIGO_CHAT_PREVIEW');
  final local = ref.watch(localChatPreviewProvider);
  if (local ||
      (kIsWeb && preview && Uri.base.origin == 'http://127.0.0.1:8461')) {
    final client = http.Client();
    ref.onDispose(client.close);
    return ProxyClient(
      FrigoApi(
        Uri.http(local ? '127.0.0.1:8482' : '127.0.0.1:8462', ''),
        'preview',
        client,
      ),
      AiProvider.huggingFace,
    );
  }
  return ref.watch(llmClientProvider);
});

final assistantAvailableProvider = Provider<bool>(
  (ref) => ref.watch(assistantClientProvider) != null,
);
