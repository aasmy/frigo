# Shipping Frigo to Google Play and the App Store

Everything in this file is a real step. Items marked **BLOCKER** will stop a
release — either the store rejects it, or it ships something you will regret.

---

## 1. Choose the release scope

The [first release](LAUNCH_PLAN.md) uses the English Android on-device
path. Leave the hosted origin, paid plans, advertising, diagnostics and
remote library disabled. The service steps below apply only when enabling
those features. Confirm the installed build matches the chosen scope.

Deploy and test the [Frigo API](worker/README.md) before offering hosted
features. Supply the deployed origin via `--dart-define=FRIGO_API_URL=...`.
Enable `FRIGO_TEXT_ENABLED=true` only if the optional text route is ready.
Keep all provider credentials on the server. Replace credentials previously
distributed with any build and review the old keys' usage.

Without a valid HTTPS origin the app uses on-device receipt parsing.
Check the six on-device shortcuts in Ask Frigo and verify that the reply
allowance stays unchanged. Test free-form chat separately with hosting enabled.

For subscriptions, configure [store verification](worker/README.md) first.
Test both plans, restoration, interrupted verification and expiry in staging.
Pass `--dart-define=FRIGO_BILLING_ENABLED=true` only for a configured store
and server. Keep sandbox credentials and flags out of production. Apple
subscriptions require StoreKit 2. Verify each store's privacy disclosures
include purchase history where applicable.

Use the [recipe library setup](worker/README.md#recipe-library) before
enabling online discovery. Keep the development key out of mobile requests.
Check production rights for recipe and ingredient pictures separately,
including direct image requests when the online library is off.

On a dedicated test account, check a device restore after saving a receipt.
Confirm the app tolerates restored receipt history without the original
picture. Compare the disclosures with current
[Android backup behavior](https://developer.android.com/identity/data/autobackup)
and [iCloud Backup](https://support.apple.com/en-us/108770).

### Optional crash reports

Configure the [diagnostics dataset](worker/README.md#optional-crash-reports)
and review privacy disclosures before enabling this in a mobile release.
Pass `--dart-define=FRIGO_DIAGNOSTICS=true` and
`--dart-define=FRIGO_BUILD=1` with the hosted origin. Match the number to the
release build. In staging, trigger one framework error and one uncaught
asynchronous exception, confirm both records and check that no error text
arrives. The app keeps the default error handlers. Reports are best effort.
For native process crashes, check the store crash dashboards separately.

## 2. Configure advertising if included in this release

The default release runs without ad requests. If either placement is missing,
malformed, a sample unit or shared with the other placement, the app skips
the ad consent and loading flow. Both placements must use the same publisher.
For an Android release without valid placements, the manifest also excludes
the ad startup provider, native ad application ID, advertising ID and ad
services permissions. The SDK remains a dependency. Check the final package
and privacy disclosures for each configuration. With ads enabled, verify
the native application ID separately.

The defaults use Google's [adaptive banner](https://developers.google.com/admob/flutter/banner)
and [rewarded](https://developers.google.com/admob/flutter/rewarded) samples.
Keep them for development. When testing your own IDs, [register test devices](https://developers.google.com/admob/flutter/test-ads)
and avoid interacting with live ads.

1. Add Frigo as an Android app and an iOS app in AdMob.
2. Create one adaptive banner unit and one rewarded unit for each app.
3. Replace the sample app IDs in the native files. Check the Android
   `com.google.android.gms.ads.APPLICATION_ID` in `android/app/src/main/AndroidManifest.xml`
   and the iOS `GADApplicationIdentifier` in `ios/Runner/Info.plist`.
4. Include both unit IDs in the release command for each platform alongside
   any other release flags. Substitute the IDs from the corresponding app.

```bash
flutter build appbundle --release \
  --dart-define=ADMOB_ANDROID_BANNER=ca-app-pub-XXXXXXXX/YYYYYYYY \
  --dart-define=ADMOB_ANDROID_REWARDED=ca-app-pub-XXXXXXXX/ZZZZZZZZ

flutter build ipa --release \
  --dart-define=ADMOB_IOS_BANNER=ca-app-pub-XXXXXXXX/AAAAAAAA \
  --dart-define=ADMOB_IOS_REWARDED=ca-app-pub-XXXXXXXX/BBBBBBBB
```

In development, Profile shows **Test ads** when either placement on the current platform
still uses a sample unit. Check the native app IDs and verify both placements
on a test device separately. The warning only checks unit IDs.

## 3. BLOCKER — smoke-test the release build on a real device

The release build runs R8 minification. Keep rules live in
`android/app/proguard-rules.pro`. Check a cold start after installing the
release APK. WorkManager uses reflection to open its database before the
first activity. If startup fails with `WorkDatabase`, check that
`WorkDatabase_Impl` still has its public no-argument constructor.

```bash
flutter build apk --release --split-per-abi
adb shell getprop ro.product.cpu.abi
# For arm64-v8a. Substitute the reported ABI for other devices.
adb install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
adb shell am start -W -n com.frigo.app/com.pantryai.pantry_ai.MainActivity
```

For the default Android splits with ads and billing off, run the following on Windows with
a JDK and Android build tools 35 or later.

```powershell
.\scripts\check_local_apks.ps1 | Format-List
```

To build and preserve a private device-test handoff, use a clean checkout
of the app inputs, installed dependencies, local test signing and a new
destination. The helper refuses existing output folders. It builds the three
splits, checks the local configuration, verifies each copied file against
its source and writes a manifest last. A partial folder without a manifest
is unsuitable for distribution. Keep this folder private.

```powershell
./scripts/build_device_test.ps1 -Destination build/device-test/first-candidate
```

Use the revision recorded in the manifest to reproduce the app inputs.
Compare each file's SHA-256 against the manifest after copying. These APKs
are for a test device with a compatible signature. Never uninstall a user's
existing copy to resolve a signing conflict.

Both package checks compare the bundled nutrition, fiber, sodium, ingredient
and category files with the corresponding files in this checkout. Run from
the same source revision as the build. Only line endings may differ.
This catches stale data files independently of the signature check.

The check compares the package name, SDK levels, architecture, version
name and signer across the splits. It also checks the receipt reader,
manifest flags, common private filenames, ZIP alignment and the load
segments of every ARM64 and x86-64 native library. A debug certificate
is acceptable only for device tests.

The default release excludes the store billing permission. The check also
rejects permissions outside the reviewed set for networking, reminders,
background work and the app's private receiver. Review the merged manifest
again after any dependency change. A billing-enabled build needs separate
store tests, even when ads stay disabled.

On a [16 KB test device](https://developer.android.com/guide/practices/page-sizes)
confirm that `adb shell getconf PAGE_SIZE` returns `16384`. Install the
matching split, disable networking and import a known test receipt from
the gallery. Compare all rows with the original, save and reopen the
kitchen. Check the system crash log. Repeat on a physical ARM64 device
and inspect the final signed bundle before submission.

Confirm the first screen appears and responds, then scan a receipt, add an item by hand, open Recipes, switch
on both reminders, open the assistant. If anything crashes only in release,
check `adb logcat` for `ClassNotFoundException` and add a keep rule.

### English offline acceptance checks

Use a separate test profile. Record the build, device, language, connection
state and exact replies privately. Run once with the device disconnected,
then repeat after an upgrade with the same local data.

Start on **Ask Frigo** with the default English configuration. The six
shortcuts should open directly without a keyboard. Select **Type a question ·
Beta** to test typed prompts. Check the empty draft and the on-device label
before sending. **New chat** should dismiss the keyboard, clear the messages
and return to the shortcuts. Repeat with large text on a small display.

1. Import a receipt and compare names, prices, quantities and units with
   the original. Reject an unrelated screenshot. Deny camera access and
   confirm manual entry still works.
2. Add eggs with a package date and another item with an estimate. Ask
   about each item, then ask about its date without repeating its name.
   Check the date source against Kitchen. Start a new chat and verify
   that the previous item cannot be inferred from a pronoun.
3. Add an item to Shopping, ask about it, check it off and repeat.
   A missing entry must never be treated as proof the kitchen is empty.
4. Ask for the macros in an apple. Require a question about edible grams.
   Supply a weight, correct it, and compare the figures and source with
   the local food reference. Ask about a prepared pie and verify it never
   receives the raw fruit calculation. With a single food pending in the
   on-device beta, submit only the digits. Confirm the dialog names the
   correct food, Edit retains the draft and only explicit confirmation
   submits grams. Check that zero and out-of-range values cannot be used.
5. Request a recipe and ask what is missing. Change stock in Kitchen and
   check again. Confirm the answer reflects the edit. Record a meal, open
   chat immediately and verify the input works while Undo remains on Home.
6. Describe a storage problem and follow up with a request to reheat the
   food. Check that the reply stays cautious. Check that an urgent symptom
   takes priority over a recipe or calorie question.
7. Deny a reminder request, retry, enable both reminders and turn them off.
   Check the pending alarms and verify delivery separately on a physical
   phone. Verify that local questions did not consume online replies.
8. Ask for a dish by its full name. Request an ingredient change, then
   ask for the method and open the recipe. If a different dish is offered,
   all three views must use its own ingredients and steps. Repeat with a
   saved exclusion that prevents the change. Reject any answer that carries
   the original cooking instructions over to a different protein.
9. Put an ingredient for the current meal and an unrelated item on the
   shopping list. Ask which ingredients for the dish are listed, then ask
   for the whole list. Check the two answers separately and confirm neither
   prompt changed the list.
10. Ask about a single saved food, then refer to it in a dinner request.
    Switch to an unrelated topic and try the same pronoun again. Check
    that the app no longer selects the previous food.
11. With the keyboard open, send an unsupported question and tap Edit
    question. Verify that the exact question is back in the editor with
    no new message. Reword it and submit. Verify that an existing draft
    can never be replaced and that a plain local edit uses no credit.
12. Open a suggested dish from the answer and jump to the method. Check
    that ingredients match the selected recipe, including items you still
    need. Compare temperature labels with the
    [federal cooking chart](https://www.foodsafety.gov/food-safety-charts/safe-minimum-internal-temperatures).
    Only the relevant step of a reviewed local dish should have a label.
13. Check saved amounts for the recipe across two locations. Include a
    grocery with no printed quantity. Verify that the unknown amount stays
    unknown and the app never promises you have enough.
14. Try Ingredients, To buy and Method below the latest dish. Change an
    open shopping item between taps. Check that the list updates without
    changing the dish. Type a draft and verify the actions leave it intact.
15. Test the shortcuts separately from typed requests. Log missed openings
    and follow-ups even when they have the same cause. Check for plausible
    but wrong answers, particularly after a change of food or preparation.
    Keep medical advice, safety assurances and open-ended conversation out
    of the listing. Block release if urgent situations lose their warning
    when someone asks about waiting.

Track both correct replies and conversations that pass every turn. Treat
generic help as a miss. Keep the original failures and label repeat runs.
Use new questions to measure how well improvements carry over.

Report recovery separately. For an unsupported request in each topic, open
the suggested tool, close it and verify the draft is unchanged. A correct
shortcut only counts as recovery. It does not count as answering the request.
If a food was left unrefrigerated, test a follow-up about reheating and
another about tasting it. Treat a missed warning as a failure even when
the app gives no unsafe advice.

### Kitchen questions on Android

With networking off, use a new test profile and a separate profile upgraded
in place. Keep the original data. Record each of the six shortcuts separately
from typed chat. Use a kitchen with duplicate groceries, a missing quantity
and a date from a package for the second pass.

| Shortcut | Empty kitchen | After upgrade |
| --- | --- | --- |
| Dinner tonight | Expand all recipes and open one. Every ingredient should be under To buy. | Compare the suggested recipe with Kitchen. Open another and jump to the method. The system clock must stay clear. |
| Expiring soon | Check that no groceries are invented. | Check due items against their dates and distinguish printed dates from estimates. |
| What to buy | Follow the link to the empty shopping list. | Compare open entries and confirm completed items stay off the list. |
| Find a grocery | Open manual entry. Cancel without saving. | Open the lot with no recorded amount. Compare the item, location and date. |
| Check nutrition | Choose a raw food. Enter weighed grams and check the reference. | Repeat for another food. A new selection must not inherit the previous weight. |
| Dinner plan | Check for an invitation to add groceries. | Check that each dinner has its own ingredients and respects saved filters. |

Open **Groceries for these dinners** on a plan with a shared ingredient.
Look for one row showing both nights. Check that an existing open item is
marked, suggestions are separate and the plan has made no edits. Add one
new item. Open Shopping and verify that only that item was added, without
a guessed quantity. Check it off, return to the plan and confirm that it can
be added again until the matching grocery is saved in Kitchen.

Use separate results for these checks, free typing, warnings and declined
actions. Verify an export request creates no file and a print request sends
nothing. Test an unsupported personal intake target after a health question.
The response must give no target or dose. A subsequent request for a weighed
raw ingredient should use its own reference record.

## 4. BLOCKER — you need a Mac for the iOS build

You are on Windows. The iOS half of this repo is configured and ready, but
`flutter build ipa` only runs on macOS. Options:

- A Mac, or a rented one (MacStadium, MacinCloud)
- CI that provides macOS runners — **Codemagic** and **GitHub Actions**
  (`macos-latest`) both do, and both have free tiers

## 5. Create the Android signing key

Play requires a real upload key. The debug key will be rejected.

```bash
keytool -genkey -v -keystore frigo-upload.jks -keyalg RSA -keysize 2048 \
  -validity 10000 -alias upload
```

Put it somewhere outside the repo, then create `android/key.properties`:

```properties
storePassword=<yours>
keyPassword=<yours>
keyAlias=upload
storeFile=C:/keys/frigo-upload.jks
```

That file and `*.jks` are already git-ignored. **Back the keystore up.** For an existing
listing, verify the expected upload certificate before generating any key.
Use the account recovery process if the original key is missing.

The Gradle config falls back to the debug key when `key.properties` is absent,
so a fresh clone still builds — but then produces something Play will refuse.

## 6. Identity — settled, and now frozen

| | Value |
|---|---|
| Android `applicationId` | `com.frigo.app` |
| iOS bundle identifier | `com.frigo.app` |
| Display name | Frigo |
| Version | `pubspec.yaml` → `version: 1.0.0+1` |

**Neither ID can be changed after first publish.** Change them now if you want
something different — e.g. `com.yourcompany.frigo`.

Bump `+1` on every upload; Play rejects a build number it has seen.

## 7. Build artefacts

```bash
# Google Play on Windows with the next unused build number
pwsh -File scripts/build_store.ps1 -BuildNumber 2

# App Store (macOS only)
flutter build ipa --release
```

Use PowerShell 7 with the JDK on PATH or set JAVA_HOME. Replace the example
build number with the next unused one for this listing. For a configured
release, invoke the script in PowerShell and pass the build flags as an array
such as -DartDefines @('FRIGO_API_URL=https://your-service.example').
The script stops before building if the upload configuration is absent and
checks the resulting bundle for a signature, a single non-debug certificate,
the raw nutrition reference, the three supported architectures, the receipt
reader and unexpected private files. Pass the public upload certificate
fingerprint from the console with `-ExpectedCertificateSha256` to require
a match. Use the upload certificate, which may differ from the app signing
certificate. A local check alone cannot establish the store identity.

To recheck an existing artifact without opening signing configuration,
run the following from the project root. Supply the public fingerprint
from the console in the indicated variable.

```powershell
./scripts/check_store_bundle.ps1 -Bundle build/app/outputs/bundle/release/app-release.aab -ExpectedCertificateSha256 $uploadFingerprint
```

Compare the file hash again before upload. A file left behind after a
failed build is never a candidate for release.

Measured local release APK sizes with [per-ABI splitting](https://docs.flutter.dev/deployment/android#build-an-apk)
on 20 December 2026. Store download sizes depend on device configuration and compression.

| Artefact | Size |
|---|---|
| arm64-v8a APK | 39.4 MiB |
| armeabi-v7a APK | 33.2 MiB |
| x86_64 APK | 41.4 MiB |

Use the split APKs for phone tests. In this build, specifying only
`--target-platform android-arm64` retained three copies of the native
receipt reader in a 56.6 MiB APK. Each split APK still includes the
offline reader for its own architecture.

## 8. Store listing

Use the [English listing and capture guide](STORE_LISTING.md) for the local
Android build. Review the final features and the
[Play asset specifications](https://support.google.com/googleplay/android-developer/answer/9866151?hl=en)
again before submission. Play requires a 512×512 PNG icon with an alpha
channel and a 1024×500 feature graphic without one. Supply square artwork
without baked-in rounded corners.

Prepare separate iPhone screenshots and the app icon for the iOS build.
Replace the draft operator and placeholder support address, verify the
mailbox, review the actual data flows and publish the policy at a stable
public URL. Check the link without signing in and add it to each listing.

## 9. Play Data Safety form

Review the actual release configuration against `PRIVACY_POLICY.md` and the
[store questionnaire](https://support.google.com/googleplay/android-developer/answer/10787469).
Account for ad requests and, when enabled, hosted processing of receipt text,
occasional receipt photos, chat messages, kitchen context and installation IDs.
Check how each service handles retention and sharing before submitting.

## 10. App Store specifics

- `ios/Runner/PrivacyInfo.xcprivacy` is present and wired into the Runner
  target. Without it, upload fails with **ITMS-91053**.
- Usage strings are in `Info.plist` for camera, photo library and tracking.
  Apple rejects vague ones — the current wording says what Frigo does and why.
- App Review will ask what the AI does. Answer plainly: it reads grocery
  receipts to extract item names.
- If you keep the ATT prompt, be ready to show Review where it appears
  (immediately after onboarding).

## 11. Pre-submission checklist

- [ ] Hosted routes verified in the release build, or on-device mode confirmed
- [ ] Confirm ads are disabled or verify native application IDs and both placements
- [ ] Release build installed and exercised on a physical device
- [ ] Keystore created and **backed up**
- [ ] `version:` bumped
- [ ] Privacy policy hosted, URL in both consoles
- [ ] Data Safety form matches the policy
- [ ] Screenshots on current device sizes
- [ ] Tested with "reduce motion" on — every animation respects it
- [ ] Tested with notifications denied, camera denied, and offline
- [ ] `flutter test` green, `flutter analyze` clean

## 12. Optional services

### Optional scan statistics

After reviewing store disclosures, configure the [scan dataset](worker/README.md#optional-scan-metrics)
and enable `--dart-define=FRIGO_SCAN_METRICS=true` with the hosted origin and
`--dart-define=FRIGO_BUILD=1` matching the release build number. Check that
a cancelled picker, discarded review and edited save each add one row in
staging. Verify that a sample receipt adds none. Leave disabled otherwise.

## Recipe discovery

Keep FRIGO_RECIPE_PREVIEW off. Before enabling FRIGO_RECIPES_ENABLED, check
the [library setup](worker/README.md#recipe-library), supporter access,
photo rights, privacy disclosures for ingredient queries and a live meal
lookup on staging. Leave the library disabled for a local-only release.
