import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app.dart';
import 'core/providers/service_providers.dart';
import 'core/services/images/image_resolver.dart';
import 'core/services/images/ingredient_catalog.dart';
import 'core/services/ads/ads_service.dart';
import 'core/services/local_store.dart';
import 'core/services/receipt_photos.dart';
import 'core/services/diagnostics.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Diagnostics.install();
  LicenseRegistry.addLicense(() async* {
    for (final font in ['Fraunces', 'DMSans']) {
      final text = await rootBundle.loadString('assets/fonts/$font-OFL.txt');
      yield LicenseEntryWithLineBreaks([font], text);
    }
  });
  await SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);

  final prefs = await SharedPreferences.getInstance();
  final store = LocalStore(prefs);
  final photos = await ReceiptPhotos.open();

  // Deterministic images: load the bundled ingredient catalog and re-attach the
  // saved name -> URL map so an item never changes picture between launches.
  await IngredientCatalog.instance.load();
  ImageResolver.instance.attachStore(store);

  // Ads start up in the background: the consent form and SDK handshake must
  // never hold the first frame.
  unawaited(AdsService.instance.init());

  runApp(
    ProviderScope(
      overrides: [
        localStoreProvider.overrideWithValue(store),
        receiptPhotosProvider.overrideWithValue(photos),
      ],
      child: const FrigoApp(),
    ),
  );
}
