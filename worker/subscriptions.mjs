import { Buffer } from 'node:buffer'
import { SignJWT, importPKCS8 } from 'jose'

const bundle = 'com.frigo.app'
const products = new Set(['frigo_pro_monthly', 'frigo_pro_yearly'])
const oauth = 'https://oauth2.googleapis.com/token'
const eligible = new Set([
  'SUBSCRIPTION_STATE_ACTIVE',
  'SUBSCRIPTION_STATE_IN_GRACE_PERIOD',
  'SUBSCRIPTION_STATE_CANCELED', // Retains access through the paid period.
])

export function playExpiry(data, product, now, allowTest) {
  if (!eligible.has(data.subscriptionState) || (data.testPurchase && !allowTest)) return null
  const expiries = data.lineItems
    .filter(item => item.productId === product && products.has(item.productId))
    .map(item => Date.parse(item.expiryTime))
    .filter(time => time > now)
  return expiries.length ? Math.max(...expiries) : null
}

async function play({ proof, product }, env, send) {
  const account = JSON.parse(env.PLAY_SERVICE_ACCOUNT)
  const key = await importPKCS8(account.private_key, 'RS256')
  const assertion = await new SignJWT({ scope: 'https://www.googleapis.com/auth/androidpublisher' })
    .setProtectedHeader({ alg: 'RS256', typ: 'JWT' })
    .setIssuer(account.client_email).setAudience(oauth)
    .setIssuedAt().setExpirationTime('5m').sign(key)
  const auth = await send(oauth, {
    method: 'POST', redirect: 'error', signal: AbortSignal.timeout(8000),
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer', assertion,
    }),
  })
  if (!auth.ok) throw Error('Authorization failed')
  const { access_token } = await auth.json()
  if (!access_token) throw Error('Missing authorization')
  const url = 'https://androidpublisher.googleapis.com/androidpublisher/v3/applications/' +
    bundle + '/purchases/subscriptionsv2/tokens/' + encodeURIComponent(proof)
  const response = await send(url, {
    headers: { Authorization: 'Bearer ' + access_token },
    redirect: 'error', signal: AbortSignal.timeout(8000),
  })
  if ([400, 404, 410].includes(response.status)) return null
  if (!response.ok) throw Error('Store unavailable')
  return playExpiry(await response.json(), product, Date.now(), env.STORE_SANDBOX === 'true')
}

export async function appleExpiry(data, original, verifier, environment, now) {
  const { Status } = await import('@apple/app-store-server-library')
  if (data.bundleId !== bundle || data.environment !== environment) return null
  for (const group of data.data) {
    for (const item of group.lastTransactions) {
      if (item.originalTransactionId !== original ||
          ![Status.ACTIVE, Status.BILLING_GRACE_PERIOD].includes(item.status)) continue
      const tx = await verifier.verifyAndDecodeTransaction(item.signedTransactionInfo)
      if (tx.originalTransactionId !== original || tx.revocationDate != null ||
          tx.isUpgraded || !products.has(tx.productId) || tx.bundleId !== bundle ||
          tx.environment !== environment) continue
      let expires = tx.expiresDate
      if (item.status === Status.BILLING_GRACE_PERIOD) {
        const renewal = await verifier.verifyAndDecodeRenewalInfo(item.signedRenewalInfo)
        if (renewal.originalTransactionId !== original) continue
        expires = renewal.gracePeriodExpiresDate
      }
      if (Number.isSafeInteger(expires) && expires > now) return expires
    }
  }
  return null
}

async function apple({ proof, product }, env, send) {
  // The verifier initialises randomness, which needs a request context.
  const { Environment, SignedDataVerifier } = await import('@apple/app-store-server-library')
  const sandbox = env.STORE_SANDBOX === 'true'
  const environment = sandbox ? Environment.SANDBOX : Environment.PRODUCTION
  const roots = env.APPLE_ROOTS.split(',').map(cert => Buffer.from(cert, 'base64'))
  const verifier = new SignedDataVerifier(roots, false, environment, bundle,
    sandbox ? undefined : Number(env.APPLE_APP_ID))
  // Verify the device's signed transaction before looking up its subscription.
  const tx = await verifier.verifyAndDecodeTransaction(proof)
  const original = tx.originalTransactionId
  if (tx.productId !== product || !original || !/^\d+$/.test(original)) return null
  const key = await importPKCS8(env.APPLE_PRIVATE_KEY, 'ES256')
  const token = await new SignJWT({ bid: bundle })
    .setProtectedHeader({ alg: 'ES256', kid: env.APPLE_KEY_ID, typ: 'JWT' })
    .setIssuer(env.APPLE_ISSUER).setAudience('appstoreconnect-v1')
    .setIssuedAt().setExpirationTime('5m').sign(key)
  const host = sandbox ? 'api.storekit-sandbox.apple.com' : 'api.storekit.apple.com'
  const response = await send('https://' + host + '/inApps/v1/subscriptions/' + original, {
    headers: { Authorization: 'Bearer ' + token },
    redirect: 'error', signal: AbortSignal.timeout(8000),
  })
  if (!response.ok) throw Error('Store unavailable')
  return appleExpiry(await response.json(), original, verifier, environment, Date.now())
}

export async function subscription(input, env, send, reply) {
  const { store, proof, product } = input
  if (!products.has(product) || typeof proof !== 'string' || !proof.trim() ||
      proof.length > 32768 || !['google_play', 'app_store'].includes(store)) return reply(400)
  const google = store === 'google_play'
  if (google && (!/^[a-zA-Z0-9._~-]+$/.test(proof) || /^\.+$/.test(proof))) return reply(400)
  if (google ? !env.PLAY_SERVICE_ACCOUNT :
    !env.APPLE_PRIVATE_KEY || !env.APPLE_ISSUER || !env.APPLE_KEY_ID || !env.APPLE_ROOTS ||
    (env.STORE_SANDBOX !== 'true' && !Number.isSafeInteger(Number(env.APPLE_APP_ID)))) {
    return reply(503)
  }
  try {
    const expires = await (google ? play : apple)(input, env, send)
    return reply(200, { active: expires !== null, expiresAt: expires })
  } catch {
    // Failed verification is never a grant. Temporary errors must allow retry.
    return reply(502)
  }
}
