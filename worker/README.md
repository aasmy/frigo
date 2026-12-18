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

## Checks before rollout

1. Run `node --test worker/index.test.mjs` from the project root.
2. Check the two [rate limit namespaces](https://developers.cloudflare.com/workers/runtime-apis/bindings/rate-limit/)
   are unique within the account. Both routes share the same counters.
3. Set provider spending limits and restrict access at the edge before opening
   traffic. The burst limits are approximate per location. A random install ID
   can be reset and does not authenticate an app or prove a subscription.
4. Deploy with `worker/wrangler.toml` and verify both routes with sample data.
   Test a disabled provider and throttling too. Expect status 503 and 429
   respectively, with no upstream details in the body.
