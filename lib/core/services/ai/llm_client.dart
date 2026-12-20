/// A clarification belongs in the conversation even when it is free.
typedef TextReply = ({String text, bool metered});

/// One LLM behind one interface, so the app can move between providers
/// (hosted API, open model, or none at all) without touching feature code.
abstract interface class LlmClient {
  /// Human-readable provider name, shown in Profile.
  String get name;

  /// Whether this client can also read an image. Receipt scanning falls back
  /// to OCR text alone when it cannot.
  bool get supportsVision;

  /// Conversational reply as plain text. [history] is a list of
  /// `{'role': 'user'|'model', 'text': ...}` turns, oldest first.
  Future<TextReply> generateText({
    required String prompt,
    String? systemInstruction,
    List<Map<String, String>> history,
    Duration? timeout,
  });

  /// A JSON value (object or list) parsed from the model's reply.
  Future<Object> generateJson({
    required String prompt,
    List<int>? imageBytes,
    String imageMime,
    Duration? timeout,
  });
}

/// The server classified a measurement request. Render only local guidance.
class LocalLookupRequired implements Exception {
  const LocalLookupRequired();
}

/// Raised for transport / quota / shape problems. Callers fall back offline.
class LlmException implements Exception {
  const LlmException(this.message);
  final String message;
  @override
  String toString() => 'LlmException: $message';
}

/// Which backend powers the AI features.
enum AiProvider {
  /// Google Gemini. Best receipt accuracy — the only one here that reads the
  /// photo itself rather than just the OCR text.
  gemini,

  /// Hugging Face Inference Providers — any open model, OpenAI-compatible.
  huggingFace,

  /// No LLM at all: the bundled offline pipeline does everything.
  offline;

  bool get supportsVision => this == AiProvider.gemini;

  String get label => switch (this) {
    AiProvider.gemini => 'Text with photo backup',
    AiProvider.huggingFace => 'Text only',
    AiProvider.offline => 'On this device',
  };

  static AiProvider fromName(String? v) => AiProvider.values.firstWhere(
    (p) => p.name == v,
    orElse: () => AiProvider.gemini,
  );
}
