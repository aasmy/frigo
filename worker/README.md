# Frigo API

The mobile app sends JSON to `POST /v1/vision` or `POST /v1/text` over HTTPS.
The server builds a fresh provider request, keeping credentials, destinations
and output limits under server control. Neither provider receives the app's
installation identifier. Keep request bodies, headers and responses out of logs.

## Configuration

Set these [secrets](https://developers.cloudflare.com/workers/configuration/secrets/)
on the service for each enabled route. The model IDs are deployment settings
and can also be supplied as plain environment variables.

| Route | Secret | Model ID |
| --- | --- | --- |
| /v1/vision | VISION_KEY | VISION_MODEL |
| /v1/text | TEXT_TOKEN | TEXT_MODEL |

Use a bare model ID for vision. Choose one that supports images, JSON responses
and system instructions. The text route requires chat completions with JSON
object output. A missing pair disables its route. Keep local values in
`worker/.dev.vars`, which Git ignores.

## Store verification

`POST /v1/subscription` accepts a store, a product and its proof. The approved
products are `frigo_pro_monthly` and `frigo_pro_yearly` for `com.frigo.app`.
An active response includes `expiresAt` in UTC milliseconds. Inactive responses
have a null expiry. Errors never grant access. Purchase tokens and signed
transactions are sensitive. Exclude request bodies and outbound URLs from logs.

- For `google_play`, supply `PLAY_SERVICE_ACCOUNT` as a JSON secret with
  access to [subscription lookups](https://developers.google.com/android-publisher/api-ref/rest/v3/purchases.subscriptionsv2/get).
  The proof is the purchase token.
- For `app_store`, supply the In-App Purchase key as PEM in `APPLE_PRIVATE_KEY`,
  plus `APPLE_KEY_ID`, `APPLE_ISSUER` and the numeric `APPLE_APP_ID`.
  Provide trusted [Apple roots](https://www.apple.com/certificateauthority/)
  in `APPLE_ROOTS` as comma-separated base64 DER. The signed StoreKit 2
  transaction identifies a subscription. Verify the signed current transaction
  and any grace period from [its latest status](https://developer.apple.com/documentation/appstoreserverapi/get-all-subscription-statuses).
  Verification uses pinned roots without online certificate revocation checks.
- Set `STORE_SANDBOX=true` only on an isolated test deployment. It selects
  Apple's sandbox and allows Play test purchases. Keep it unset in production.
  Test purchases, restores, renewal, refunds, expiry and service outages in
  both stores before enabling sales. A receipt check alone cannot associate
  ownership with an app account or enforce hosted quotas.

## Checks before rollout

1. Run `npm ci` and `npm test` in `worker/`.
2. Check the two [rate limit namespaces](https://developers.cloudflare.com/workers/runtime-apis/bindings/rate-limit/)
   are unique within the account. All routes share the same counters.
3. Set provider spending limits and restrict access at the edge before opening
   traffic. The burst limits are approximate per location. A random install ID
   can be reset and does not authenticate an app or prove a subscription.
4. Deploy with `worker/wrangler.toml` and verify enabled routes with sample data.
   Test a disabled provider and throttling too. Expect status 503 and 429
   respectively, with no upstream details in the body.


## Optional crash reports

Enable [Analytics Engine](https://developers.cloudflare.com/analytics/analytics-engine/get-started/)
on the target account and configure a dataset in that deployment.

```toml
[[analytics_engine_datasets]]
binding = "DIAGNOSTICS"
dataset = "frigo_diagnostics"
```

Without this binding, `POST /v1/diagnostics` returns 503. Requests use a
random session key for rate limiting. The row contains only platform, error
source, category, first app frame, up to five app frames and the build number.
Keep per-request logging off. Treat all counts as untrusted estimates.
Check recent reports with the dataset SQL API.

```sql
SELECT blob1 AS platform, double1 AS build, blob2 AS source, blob3 AS category,
       blob4 AS location, SUM(_sample_interval) AS reports
FROM frigo_diagnostics
WHERE timestamp > NOW() - INTERVAL '1' DAY
GROUP BY platform, build, source, category, location
ORDER BY reports DESC
```

## Optional scan metrics

To count real camera and gallery attempts, configure a separate dataset.

```toml
[[analytics_engine_datasets]]
binding = "SCAN_METRICS"
dataset = "frigo_scans"
```

`POST /v1/scan-metrics` accepts one summary per completed attempt. A retry
starts another attempt. A quota stop precedes the picker. A reader of
`none` means review was never reached. A fallback is a local result after a
hosted attempt. Demo scans are excluded. Reports are best effort, so offline
use, force quits and dropped requests will be undercounted. These figures
measure attempts, not unique people. Keep request logging off.

```sql
SELECT blob1 AS platform, double1 AS build, blob2 AS source,
       blob3 AS outcome, blob4 AS reader,
       SUM(_sample_interval) AS attempts,
       SUM(double2 * _sample_interval) AS edited
FROM frigo_scans
WHERE timestamp > NOW() - INTERVAL '7' DAY
GROUP BY platform, build, source, outcome, reader
ORDER BY attempts DESC
```

## Recipe library

Set MEALDB_KEY as a server secret with a supporter key authorized for the
release. The [provider terms](https://www.themealdb.com/api.php) reserve
the development key for testing and education. The service refuses that key.
Deploy with the RECIPE_LIMIT binding. Check POST /v1/recipes with an install
header and a JSON body such as `{"query":"filter.php?i=chicken_breast"}`.
Only ingredient filters, numeric meal lookups and random meals are supported.
The provider receives the ingredient slug or meal request. No install header,
chat history or shopping list is forwarded. Each network and install has a
separate limit of 120 recipe requests per minute.

Enable mobile discovery with `--dart-define=FRIGO_RECIPES_ENABLED=true`
and a configured app API origin after checking the route. Omit this flag
to use local discovery. A local development web build can use
`--dart-define=FRIGO_RECIPE_PREVIEW=true` with sample inventory only.
Never publish a preview build.

## Conversation only

Configure CHAT_MODEL and the server secret CHAT_API_KEY together in an
isolated staging environment. Use a pinned snapshot that supports strict
JSON schemas in chat completions and reasoning effort set to none. Either
setting enables routing for plain chat on both endpoints. A missing partner
returns 503. No failover occurs. Scan and structured recipe requests still
use their existing providers. Leave private research endpoints disabled.

The service sends the question, recent exchanges and kitchen snapshot to
the fixed API endpoint with storage disabled. Never put credentials in the
app, log prompts or enable this path for users without privacy review.
Installation IDs stay on the proxy. The caller cannot choose the model,
endpoint, output budget or schema.

Advice is qualitative. A lookup returns a localized server prompt and
the lookup flag. The client should switch to its own ingredient and weight
flow. The server rejects incomplete, repetitive or quantitative advice.
The text screen is conservative and cannot detect every paraphrase.
Validate actual Arabic and English generations separately before release.

## Experimental cooking chat

Leave KITCHEN_CHAT_URL and KITCHEN_CHAT_TOKEN unset in release environments.
The current research adapters failed safety review. The loopback evaluator
has no public endpoint. Never expose the preview server or tunnel it online.

For a private staging service, configure both values server side. Use HTTPS
with no query or embedded credentials and a dedicated bearer secret of at
least 32 characters. Do not combine this route with the hosted chat settings.
Only plain conversation requests on either inference route are eligible.
Structured receipts, images and recipe generation stay on their existing
providers. Neither chat path forwards the install ID or other provider keys.

Use /v1/chat/completions for reviewed Arabic and English cooking advice.
The private inference server must support a grammar and a single normal
completion. It receives the question, preferences and up to two recent
exchanges. The gateway filters the choices and renders the selected tip
itself. An unrecognized or incomplete selection fails closed. Reference
requests and direct clarifications do not require inference.
The gateway marks direct tips, clarifications and declined requests with
`unmetered: true`. The app retains conversational context for these replies.
Only a locally validated answer counts toward the daily allowance. A lookup
uses the app's separate private nutrition flow.

The older /v1/text research endpoint receives the full kitchen context and
recent turns and accepts plain replies. Keep it disabled. Confirm consent,
retention, logging policy and service capacity before enabling this path.
Missing or invalid private configuration after partial activation fails
closed. Removing both settings restores existing routing.
