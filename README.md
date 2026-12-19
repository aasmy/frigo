# Frigo

AI-powered kitchen inventory & meal assistant.
**Scan your receipt. Know what you have. Cook before it goes bad.**

Flutter MVP for iOS + Android. This build delivers the app shell, design system,
data models, navigation, the full offline service layer (mocked OCR + AI), and
every MVP screen — Home, Kitchen, and the Scan → Confirm → Kitchen flow are the
hero paths.

---

## Running

```bash
flutter pub get
flutter run
flutter test
flutter analyze
```

### Windows build notes

- **Keep the project path free of spaces and `&`** (it lives at `D:\pantry_ai`).
  The Android Gradle wrapper fails otherwise (`'Meal' is not recognized…`).
- `android/gradle.properties` sets `kotlin.incremental=false` and
  `kotlin.compiler.execution.strategy=in-process` to dodge a Kotlin Build Tools
  daemon bug that corrupts incremental caches
  (`Could not close incremental caches … is already registered`). If that error
  ever reappears: kill stray `java` / `KotlinCompileDaemon` processes, then
  `flutter clean` and delete `build/`, `android/.gradle/`, `.dart_tool/`.

New kitchens start empty. Try a sample receipt from Scan, or load sample items under Profile → Manage local data in a debug build.

## Architecture

```
lib/
  main.dart                 # SharedPreferences load + ProviderScope override
  app.dart                  # MaterialApp.router + theme
  core/
    config/                 # demo data
    theme/                  # colors, spacing, typography, ThemeData
    routing/                # go_router config + route names
    models/                 # InventoryItem, Receipt(+Item), Recipe, prefs, enums…
    services/
      ocr/                  # OcrService (interface) + MockOcrService
      ai/                   # AiService (interface) + MockAiService, lexicon, templates
      expiration/           # pure shelf-life fallback
      notifications/        # policy, copy + real local scheduling
      local_store.dart      # SharedPreferences-backed offline cache
    repositories/           # Riverpod Notifiers: inventory, receipts, shopping, prefs, recipes
  features/
    app/                    # splash, bottom-nav shell
    onboarding/ auth/       # 3-slide intro + optional prefs; mock sign-in
    home/ inventory/        # Home, Kitchen, search, item details, manual add
    scan/                   # ScanController state machine + screens
    recipes/                # list, details, cook-update, rescue mode
    receipts/ shopping/ settings/
  shared/widgets/           # InventoryItemTile, ExpirationBadge, ReceiptItemRow,
                            # RecipeCard, IngredientStatusRow, StorageFilter,
                            # KitchenSearchBar, EmptyState, LoadingReceiptState,
                            # AiSuggestionCard, PrimaryButton, AppCard…
```

**State**: `flutter_riverpod`. Each collection is a `Notifier` that reads/writes
`LocalStore` synchronously, so the UI never waits on a network call. Recipe
generation is a `FutureProvider` off inventory + preferences.

**Navigation**: `go_router` with a `StatefulShellRoute` for **Home / Kitchen /
Recipes / Profile** and a prominent centre Scan button that pushes the
full-screen flow. Profile holds preferences, notifications toggles, shopping
list, receipt history, AI status, and the (red) data-deletion actions.

**Kitchen row actions**: swipe a row left for **Edit** and **Delete**
(red) via `flutter_slidable`. Delete always confirms through
`confirmDestructive` — one shared dialog with a red confirm button, used
everywhere an item / receipt / account is removed. Edit opens the shared
`showEditItemSheet`.

**Smart Manual Add & Edit**: as you type the name (debounced), an instant
offline knowledge-base guess sets category / unit / storage / image, then Gemini
refines it — "chicken" → grams, Meat, Freezer; "potato" → bag, Produce, Pantry —
all before you press Add. The same live inference runs in the **Edit item**
sheet. Manual edits to a field are respected and not overwritten. **Unit is a
dropdown** of common grocery units (`piece`, `g`, `kg`, `L`, `bunch`, `can`, …)
with a **"Custom…"** entry that reveals a free-text field — used in Manual Add,
Edit, and the receipt confirmation editor (`UnitField` widget).

### Recipes: more, real, and diet-aware

- **`recipeSuggestionsProvider`** — the "for your kitchen" picks. Gemini when a
  key is set; otherwise `MockAiService.generateRecipes` now pulls **real recipes
  from TheMealDB** (`RecipeApiService.discoverByInventory` — free, no key) built
  around your actual ingredients, with photos, steps and cook times; falls back
  to the built-in templates only if the API is unreachable.
- **"Discover more"** section on the Recipes tab — a browsable feed
  (`discoverMoreProvider` → `RecipeApiService.random`) with a **Load more**
  button that keeps appending fresh recipes.
- **Diet** is honoured end-to-end: a diet chip on the Recipes tab switches it
  inline (writes preferences), the Gemini prompt gets an explicit rule
  (`halal` → no pork / no alcohol; `vegan` → fully plant-based; …), and
  **`RecipeDiet.allows`** is a final keyword filter applied to *every* recipe
  list (Gemini, TheMealDB, templates) plus the `excludedIngredients` allergy
  list — so a preference is never silently ignored.

### Android home screen

Long press the home screen, open Widgets and add Frigo · Use soon. The
widget lists up to three groceries due today or in the next two days.
Changes are sent locally when inventory changes. Android also requests
periodic refreshes, so the list can roll over while Frigo is closed.

### Hosted and on-device processing

The default build uses the local receipt parser, food knowledge base and recipe
fallbacks. A connected mobile build sends structured requests through the
[Frigo API](worker/README.md). Only the server holds provider credentials.
The app sends OCR text first. The vision route can also receive an image when
recognition produces too little usable text.

Set `--dart-define=FRIGO_API_URL=https://api.example.org` to the deployed
origin when building the app. Enable the optional text provider with
`--dart-define=FRIGO_TEXT_ENABLED=true` once its server route is configured.
Web previews and builds without a valid HTTPS origin use on-device mode.
Profile shows the effective provider. Local actions keep working when a
remote request times out, fails or returns malformed data.

### The AI contract

`AiService` exposes the four spec tasks and **only ever returns validated,
structured data** — never free text:

| Method | Spec task |
|---|---|
| `parseReceipt(ocrText, imagePath)` | A + B — parse & normalize |

**Receipt latency.** On-device ML Kit OCR runs first and is free. When it returns
a usable scan (8+ non-empty lines, 4+ of them containing digits, 120+ chars) the
Gemini call is **text-only** — measured at ~10 s. The receipt photo is attached
only when OCR came back too thin to trust, because the same call with the image
costs 60-120 s for no better result on a legible receipt. Text calls use
`AppConfig.aiTimeout` (30 s); the rare vision call uses `aiVisionTimeout` (120 s)
and the photo is downscaled to 1600 px / q72 before upload. `AiHealth` records
every success and fallback, so a silent downgrade is visible in Profile and as a
"Read offline" banner on the confirmation screen.
| `normalizeName(raw)` | B — single-name normalize (Manual Add) |
| `estimateShelfLife(...)` | C — shelf-life estimate |
| `generateRecipes(...)` | D — 3–5 recipes from inventory |

#### Scan → text: real on-device OCR

`MlKitOcrService` runs Google ML Kit text recognition on the captured photo —
on the phone. Only the explicit sample action uses canned text. Camera and
recognition failures offer a retry with the original source or manual entry.
Only a successful hosted read spends a scan. The sample and on-device paths
also use local freshness estimates when confirming a receipt.

The on-device readers require iOS 15.5 or newer. Run `pod install` from
`ios/` on a Mac before opening the workspace.

#### Product barcodes

Open Add food and photograph one EAN-8, EAN-13 or UPC-A barcode. The first
time, enter a name. Saving links the code to that name on the device.
Later scans suggest the name for a new purchase. No old quantity or date is
copied. Clear kitchen also removes the saved names.

Android requests the decoder through Play services at install time. If it is
still downloading, add the item by hand. Receipt OCR remains bundled.

#### Receipt *understanding* — structure first

[`ReceiptParser`](lib/core/services/ai/receipt_parser.dart) doesn't try to read
every line. It works out the **shape** of the receipt, then classifies lines
inside the item window — which is what lets it survive very different layouts
(Walmart, Costco, Superstore, Save-On, …):

```
raw OCR dump
  → preprocess: fix l/O/S↔1/0/5 inside number tokens, re-join split price lines
  → find the item block: after the first DEPARTMENT header (or first priced
      line) … until SUBTOTAL / TOTAL — everything else (address, card number,
      Ref/Auth, EMV hash, "retain this copy", points blurb) is ignored
  → per line inside the block, classify as:
      • continuation  ("0.275 kg @ $6.59/kg", "3 @ $2.00", Gross/Tare/Net)
                       → merge weight + price onto the item above
      • department header / tax-code-only / junk → skip
      • item → strip PLU/UPC code, prices, "@ x/kg", trailing tax flags (MRJ, F)
  → tokenize + expand abbreviations   (CHKN BRST BNLS → chicken breast boneless,
      TOV → tomato vine, YLW → yellow)
  → fuzzy-match against a food knowledge base   (food_knowledge_base.dart)
  → canonical name + category + unit + storage + confidence
```

Merchant detection uses word boundaries + aliases (RCSS / "REAL CANADIAN" /
SUPERSTORE → *Real Canadian Superstore*; `\bMETRO\b` won't match "METROTOWN").
Date detection tries YY/MM/DD, DD/MM/YYYY and MM/DD/YYYY and picks the reading
closest to today that isn't in the future. Covered by
`test/receipt_understanding_test.dart` (Walmart / Costco / Save-On / Superstore /
garbled-OCR fixtures).

So `BNN ORG` becomes **Bananas** (Produce), `CHK BRST BNLS` becomes
**Chicken Breast** (Meat, Fridge), `DOVE SOAP` is recognised as **non-food** and
kept off the kitchen list. Anything the KB can't place still gets a cleaned,
title-cased name, a category guess, and a low confidence score that the
confirmation screen surfaces as "Best guess — tap to check".

### Design system

Warm paper surfaces and pine actions frame the illustrated scenes. Freshness
uses green, ochre, terracotta and blue alongside explicit labels. The app bundles
Fraunces for display type and DM Sans for controls and reading, so the first
launch works offline. Their licenses are in `assets/fonts/`.

### Food & recipe images (free, no key)

- **Item thumbnails** — deterministic by construction. `ImageResolver` resolves
  a name in this order and never guesses:
  1. **`assets/data/ingredients.json`** — a bundled catalog of 892 ingredient
     names, every one verified (HTTP 200) to have an image at
     `themealdb.com/images/ingredients/<Name>-Medium.png`. Matching uses a
     **subset rule**: a catalog entry only wins if *every* one of its tokens
     appears in the query, so "Salmon Fillet" can never resolve to "Anchovy
     Fillet". Where a more specific entry exists ("Basmati Rice", "Ground
     Cinnamon"), it is preferred over the generic one.
  2. **Wikipedia exact page** only (`page/summary/<Title>`) — never Wikipedia
     *search*, which was the source of the same item showing different pictures
     on different runs.
  3. Otherwise **nothing** → a tinted category icon.
  Positive results are written through to `LocalStore.kImageCache`, so an item
  keeps the same picture across app launches; concurrent lookups for one name
  are de-duplicated. The URL is also stored on the item
  (`InventoryItem.imageUrl`) at add time and backfilled by `InventoryNotifier`.
  Covered by `test/image_catalog_test.dart` and `test/image_coverage_test.dart`.
- **Recipe photos** — recipes sourced from TheMealDB carry their own real photo.
  Template/offline recipes deliberately show an illustrated emoji block rather
  than a stock photo looked up by ingredient, which reliably showed a *different*
  dish than the one named on the card.
- Images load through `cached_network_image` (disk cache), so once seen they
  render instantly and work offline.
- `AppConfig.networkImagesEnabled` (default `true`) gates all network image
  loads; widget tests set it `false`. Android `INTERNET` permission is declared
  in the manifest.

### Tiers, quotas and the paywall

Free is metered only where a use costs real money. Everything that costs Frigo
nothing - manual items, inventory size, freshness tracking, reminders, shopping
suggestions, and recipes from TheMealDB - is unlimited on both tiers.

| | Free | Pro |
|---|---|---|
| AI receipt scans | **10 / month** (+3 per rewarded ad) | unlimited |
| Ask Frigo replies | **5 / day** | unlimited |
| Ads | banner | none |
| Everything else | unlimited | unlimited |

`Entitlements` holds tier + counters and computes rollover from stored dates in
`rolled()`, so a month that passed while the app was closed resets on the next
read - there is no timer to miss. `EntitlementNotifier` is the only writer, and
spends bonus scans before the monthly allowance so a rewarded ad pays off
immediately. Covered by `test/entitlements_test.dart`.

The paywall opens from three places, and each says *why*: out of scans, out of
assistant replies, or the Profile banner. Running out is framed as a pause, not
a wall - the copy names what still works.

**Frigo Pro** requires an HTTPS origin and `--dart-define=FRIGO_BILLING_ENABLED=true`.
Enable it only after testing the [store verification route](worker/README.md).
The app checks owned subscriptions at launch, at expiry and on restore. Only a
verified future expiry activates Pro. Access is kept in memory for the session.
After an offline launch, reconnect and use Restore purchases. Free features
remain available. Server-side quota enforcement is still separate work.

### Ads

A single anchored adaptive banner lives in `ScaffoldWithNav`, above the nav
bar. That placement is the whole policy:

- Scan, confirm, item details and cook are **full-screen routes above the
  shell**, so they are ad-free structurally — no rule to remember and no way to
  accidentally put an ad in the middle of a task.
- The banner occupies **zero height until an ad loads**, so a failed fill looks
  like nothing rather than a grey hole, and nothing shifts underneath the user.
- No interstitials. An interstitial after a receipt scan would land exactly
  where the user feels good about the app.

Consent is handled by Google's UMP SDK before the first request (required in
the EEA/UK), and iOS App Tracking Transparency is requested **after
onboarding**, not at cold start. Builds default to Google's *test* ad units and
Profile shows a "Test ads" notice until real IDs are passed via `--dart-define`.
See `STORE_RELEASE.md`.

### Motion

`lib/shared/motion/` holds the whole vocabulary: `FadeSlideIn` (staggered list
entrances), `PressFeedback` (press-scale that coexists with the ink ripple),
`AnimatedCounter`, `SwapFade`, `FreshnessRing` and `SuccessCheck`. Three rules:
motion explains a change rather than decorating one; entrances are short and
come from where the content belongs; and **every animation checks
`reduceMotion(context)`**, so the app is fully usable with the platform's
reduce-motion setting on.

### Illustrations

`assets/illustrations/` holds eight original scenes with the paper grain baked
into each WebP. Onboarding uses 4:3 portraits. Empty states, scan success and
the recipe connection error use wider 16:9 compositions. Each scene is 400
logical pixels wide, with matching 2x and 3x assets for denser displays.

`FrigoIllustration` keeps the aspect ratio and sizes the decode to the panel.
`test/motion_and_art_test.dart` loads each density from the app bundle and
checks the decoded dimensions.

### Reminders

Two scheduled local notifications, no more: an **expiry summary at 5:30pm** and a
**"what to cook" idea at 6:00pm** — early evening, while there is still time to
act. `LocalNotificationService` (flutter_local_notifications + timezone) does the
scheduling; `NotificationScheduler` re-writes the body whenever inventory or
preferences change, because the text is baked in at schedule time. Permission is
requested the moment a switch is turned on, never at launch, and the switch
reverts with an explanation if the user declines. Scheduling is inexact on
purpose (`AndroidScheduleMode.inexactAllowWhileIdle`) to stay off Android 14's
`SCHEDULE_EXACT_ALARM` settings gate. `AppConfig.notificationsEnabled` gates it
for tests.

### AI assistant (chat)

**Ask Frigo** — a chat screen (`/assistant`) backed by `LlmClient.generateText`
with a `systemInstruction` and multi-turn history. Every message rebuilds a fresh
context string from the **current inventory** (item · qty · freshness),
**preferences** (diet, allergies, max cook time), the **shopping list** and
**recently cooked** recipes, so answers reflect reality and respect the diet.
Suggested prompt chips ("What can I cook tonight?", "What's expiring?", "What
should I buy?", "3-day dinner plan"). Reached from the Home header ✨ button and
Profile → Ask Frigo. Available when a hosted provider is selected.

### Shopping list

- Reachable from the **Kitchen header cart icon** (with a to-buy badge) and a
  **Home card** — not just buried in Profile.
- **Smart "Suggested for you"** section (`ShoppingSuggestionEngine` via
  `shoppingSuggestionsProvider`): staples you've run out of, staples running low,
  and perishables that are past their best — each with a one-line reason and a
  one-tap Add. Recipe-missing ingredients still land in a separate "From recipes"
  section.

### Persistence

Everything the user adds (inventory, receipts, shopping list, preferences,
cooked-recipe history) is written to `SharedPreferences` via `LocalStore` on
every mutation and reloaded on launch. Clearing the kitchen leaves it empty.

## Shipping

`STORE_RELEASE.md` is the release runbook: signing, store identity, the Data
Safety form, the privacy manifest, and the blockers that will stop a submission.
`PRIVACY_POLICY.md` is the policy both stores require you to host.

Optional mobile error reports are configured in the [release guide](STORE_RELEASE.md#optional-crash-reports).

Before distributing a connected build, verify the configured routes with
sample data and review the [deployment checklist](worker/README.md).

## Not yet wired (intentional MVP cuts)

- Real Supabase auth/DB/storage — models & repos are shaped for the schema in
  the brief; persistence is local-only for now. There is no sign-in: the app is
  deliberately account-free.
- Scan funnel analytics.
- An ad-free in-app purchase, which usually out-earns banners.
- Camera capture uses `image_picker`; the mock pipeline runs even without a
  camera so the flow is always demoable ("Use a sample receipt").

## Previewing without a device

`flutter run -d chrome` runs the whole
UI in a browser, which is the fastest way to review layout and motion from a
Windows machine. Ads, on-device OCR and notifications are all platform-guarded
and simply no-op there; everything else, including the AI calls and the image
resolver, works. The web target is a development convenience — Frigo ships to
Android and iOS only.
