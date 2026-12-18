import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'mock_ocr_service.dart';
import 'ocr_service.dart';

/// Sample data is reserved for an explicit sample request.
class MlKitOcrService implements OcrService {
  MlKitOcrService({OcrService? fallback})
      : _fallback = fallback ?? MockOcrService();

  final OcrService _fallback;
  final TextRecognizer _recognizer =
      TextRecognizer(script: TextRecognitionScript.latin);

  @override
  Future<OcrResult> extractText({String? imagePath}) async {
    if (imagePath == null) return _fallback.extractText();
    try {
      final input = InputImage.fromFilePath(imagePath);
      final recognized = await _recognizer.processImage(input);
      final text = recognized.text.trim();
      // Count non-empty lines rather than ML Kit blocks — receipts often come
      // back as one tall block.
      final lines =
          text.split('\n').where((l) => l.trim().isNotEmpty).length;
      return OcrResult(rawText: text, blockCount: lines);
    } catch (_) {
      throw const OcrException(
        "Couldn't open this receipt. Try another photo or add items by hand.",
      );
    }
  }

  void dispose() => _recognizer.close();
}
