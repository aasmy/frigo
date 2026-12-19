import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/models/enums.dart';
import 'package:pantry_ai/core/services/ai/label_classifier.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'food groups agree with independent scoring of the bundled weights',
    () async {
      final classifier = await LabelClassifier.load('categories');
      expect(classifier.category('RADISHES'), FoodCategory.produce);
      expect(classifier.category('muffins'), FoodCategory.bakery);
      expect(classifier.category('tofu'), FoodCategory.pantry);
      expect(classifier.category('cheese'), FoodCategory.dairy);
      expect(classifier.category('turkey'), FoodCategory.meat);
    },
  );

  test(
    'unknown words and weak evidence leave the choice to the person',
    () async {
      final classifier = await LabelClassifier.load('categories');
      for (final label in [
        '',
        '12345',
        'unknownxyz',
        'asparagus',
        'paprika',
        'eggs' * 80,
      ]) {
        expect(classifier.category(label), isNull, reason: label);
      }
    },
  );
}
