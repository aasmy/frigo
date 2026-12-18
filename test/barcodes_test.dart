import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pantry_ai/core/providers/service_providers.dart';
import 'package:pantry_ai/core/repositories/barcode_repository.dart';
import 'package:pantry_ai/core/services/barcode_reader.dart';
import 'package:pantry_ai/core/services/local_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('EAN and UPC use check digits and preserve significant zeroes', () {
    expect(productCode('96385074'), '96385074');
    expect(productCode('4006381333931'), '4006381333931');
    expect(productCode('036000291452'), '0036000291452');
    for (final bad in [
      null,
      '',
      '00000000',
      '1234',
      '96385075',
      '4006381333930',
      '03600029145x',
      'https://example.org',
    ]) {
      expect(productCode(bad), isNull);
    }
  });
  test('multiple distinct products must be photographed separately', () {
    expect(
      singleProductCode(['036000291452', '0036000291452']),
      '0036000291452',
    );
    expect(
      () => singleProductCode(['96385074', '4006381333931']),
      throwsA(BarcodeProblem.multiple),
    );
    expect(
      () => singleProductCode([null, 'bad']),
      throwsA(BarcodeProblem.unreadable),
    );
  });
  test('saved names can be corrected and cleared across launches', () async {
    SharedPreferences.setMockInitialValues({});
    final store = LocalStore(await SharedPreferences.getInstance());
    ProviderContainer open() {
      final container = ProviderContainer(
        overrides: [localStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      return container;
    }

    final names = open().read(barcodeNamesProvider.notifier);
    names.remember('036000291452', 'Milk');
    names.remember('0036000291452', ' Oat milk ');
    names.remember('bad', 'Bad code');
    final reopened = open();
    expect(reopened.read(barcodeNamesProvider), {'0036000291452': 'Oat milk'});
    reopened.read(barcodeNamesProvider.notifier).clear();
    expect(open().read(barcodeNamesProvider), isEmpty);
  });
}
